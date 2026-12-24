import Foundation
import CoreLocation
import UIKit
import FirebaseAuth

/// Laufende Gruppenfahrt, an der ich teilnehme (höchstens eine). Teilt den Standort nur zwischen ausdrücklichem Beitreten
/// und Ende und nur mit den Mitfahrern; innerhalb der privaten Zone aus der Karte wird nichts geteilt.
///
/// Sparsam: Ortung mit 15-m-Filter, eigene Position und die der anderen in einem Aufruf. Takt vom Server (15 s, große Gruppen
/// 30 s); bei dunklem Bildschirm mindestens 30 s, im Stand 60 s.
@MainActor final class GroupRideCenter: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = GroupRideCenter()

    @Published private(set) var groupId: String?
    @Published private(set) var groupName = ""
    @Published private(set) var ride: GroupRide?
    @Published private(set) var here: CLLocation?
    @Published private(set) var insideZone = false
    @Published private(set) var offline = false
    /// iOS gibt der App nur einen ungefähren Standort: Die anderen sehen mich dann nicht.
    @Published private(set) var needsPreciseLocation = false
    @Published var notice: String?

    var isRiding: Bool { groupId != nil }
    /// Solange die Karte der Fahrt offen ist, wird häufiger abgeglichen.
    var mapVisible = false { didSet { if mapVisible && !oldValue && isRiding { startLoop() } } }

    private let manager = CLLocationManager()
    private let locator = CurrentLocationOnce()
    private let repo = GroupRideRepository.shared
    private var loop: Task<Void, Never>?
    private var accountUid: String?
    private var anchor: CLLocation?
    private var lastMoved: TimeInterval = 0
    private static let filterMeters: CLLocationDistance = 15

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = Self.filterMeters
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor in
                guard let self, self.isRiding, uid != self.accountUid else { return }
                self.stopLocal()
            }
        }
    }

    // MARK: Beitreten und Ende

    /// Erst nach der Zustimmung im Dialog aufrufen. Gibt den Stand nach dem Beitritt zurück, bei Fehlern nil (`notice` erklärt).
    func join(groupId: String, groupName: String, start: Bool) async -> GroupRide? {
        guard AppSwitches.locationEnabled else { notice = AppSwitches.locationOffText; return nil }
        // Fragt bei Bedarf nach der Standortfreigabe; „Beim Verwenden der App“ genügt.
        var first = manager.location
        if manager.authorizationStatus == .notDetermined { first = await locator.fetch() }
        guard [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) else {
            notice = featureText("Ohne Standort geht die Gruppenfahrt nicht. Erlaube ihn in den iOS-Einstellungen.", "A group ride needs your location. Allow it in iOS Settings.")
            return nil
        }
        if let current = self.groupId, current != groupId { leave() }
        do {
            guard let joined = try await repo.join(groupId: groupId, start: start), joined.joined else { throw GroupRideError(reason: "RIDE_ENDED") }
            accountUid = Auth.auth().currentUser?.uid
            self.groupId = groupId
            self.groupName = groupName
            ride = joined
            here = first.flatMap { (0...100).contains($0.horizontalAccuracy) && $0.timestamp.timeIntervalSinceNow > -100 ? $0 : nil }
            lastMoved = ProcessInfo.processInfo.systemUptime
            needsPreciseLocation = manager.accuracyAuthorization == .reducedAccuracy
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            startLoop()
            return joined
        } catch {
            notice = (error as? GroupRideError ?? GroupRideError(reason: "")).errorDescription
            return nil
        }
    }

    /// Wirkt auf dem Gerät sofort; der Server wird benachrichtigt, bis er bestätigt hat (sonst läuft die Position dort ab).
    func leave(endForAll: Bool = false) {
        guard let left = groupId else { return }
        stopLocal()
        let account = accountUid
        Task {
            var forAll = endForAll
            for wait in [2, 5, 15, 30, 60] as [UInt64] {
                // Inzwischen wieder beigetreten oder abgemeldet: nichts mehr zurücknehmen.
                guard groupId != left, Auth.auth().currentUser?.uid == account else { return }
                do { try await repo.leave(groupId: left, endForAll: forAll); return } catch {
                    if (error as? GroupRideError)?.reason == "NOT_STARTER" { forAll = false; continue }
                    if wait == 2 { notice = featureText("Kein Netz: Dein letzter Standort verschwindet bei den anderen nach spätestens 10 Minuten.", "No connection: your last location disappears for the others within 10 minutes.") }
                    try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
                }
            }
        }
    }

    private func stopLocal() {
        loop?.cancel(); loop = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.distanceFilter = Self.filterMeters
        groupId = nil; groupName = ""; ride = nil; here = nil; anchor = nil
        insideZone = false; offline = false; needsPreciseLocation = false
    }

    // MARK: Abgleich

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.sync()
                guard !Task.isCancelled, self.isRiding else { return }
                do { try await Task.sleep(nanoseconds: UInt64(self.interval * 1_000_000_000)) } catch { return }
            }
        }
    }

    private var interval: TimeInterval {
        let base = ride?.nextSync ?? 15
        let watching = mapVisible && UIApplication.shared.applicationState == .active
        let still = ProcessInfo.processInfo.systemUptime - lastMoved > 60
        if still { return watching ? max(base, 30) : 60 }
        return watching ? base : max(base, 30)
    }

    private func sync() async {
        guard let id = groupId else { return }
        guard AppSwitches.locationEnabled else { notice = AppSwitches.locationOffText; leave(); return }
        // Im Stand meldet iOS wegen des Filters nichts mehr: kurz ohne Filter messen, statt eine alte Position als neu auszugeben.
        if here.map({ $0.timestamp.timeIntervalSinceNow < -45 }) ?? true { manager.distanceFilter = kCLDistanceFilterNone }
        updateZone()
        let fresh: CLLocation? = here.flatMap { $0.timestamp.timeIntervalSinceNow > -100 ? $0 : nil }
        do {
            let result = try await repo.sync(groupId: id, location: fresh, hidden: insideZone)
            guard groupId == id, !Task.isCancelled else { return }
            if offline { offline = false }
            guard let result, result.joined else {
                stopLocal()
                notice = featureText("Die Gruppenfahrt ist zu Ende. Dein Standort wird nicht mehr geteilt.", "The group ride has ended. Your location is no longer shared.")
                return
            }
            if ride != result { ride = result }
        } catch {
            guard groupId == id, !Task.isCancelled else { return }
            if !offline { offline = true }
        }
    }

    /// Private Zone der Karte (nur auf diesem Gerät bekannt). Die Ungenauigkeit zählt zugunsten der Zone.
    private func updateZone() {
        let share = LiveShare.shared
        var inside = false
        if let zone = share.zone, let here {
            inside = here.distance(from: CLLocation(latitude: zone.latitude, longitude: zone.longitude)) <= share.zoneRadius + here.horizontalAccuracy
        }
        if insideZone != inside { insideZone = inside }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let value = locations.last else { return }
        Task { @MainActor in self.handle(value) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.isRiding else { return }
            self.needsPreciseLocation = self.manager.accuracyAuthorization == .reducedAccuracy
            if ![.authorizedAlways, .authorizedWhenInUse].contains(self.manager.authorizationStatus) {
                self.leave()
                self.notice = featureText("Standort entzogen: Du fährst nicht mehr mit.", "Location access removed: you have left the ride.")
            }
        }
    }

    private func handle(_ value: CLLocation) {
        guard isRiding, value.horizontalAccuracy >= 0, value.horizontalAccuracy <= 100, abs(value.timestamp.timeIntervalSinceNow) < 30 else { return }
        if manager.distanceFilter != Self.filterMeters { manager.distanceFilter = Self.filterMeters }
        if let anchor, value.distance(from: anchor) < 25 {} else {
            anchor = value
            lastMoved = ProcessInfo.processInfo.systemUptime
        }
        here = value
    }
}
