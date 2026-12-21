import Foundation
import CoreLocation
import CoreMotion
import FirebaseAuth
import FirebaseFunctions

/// Automatischer Standort während der Fahrt (Server: `live-riders.js`).
///
/// - Die private Schutzzone steht nur auf diesem Gerät. Innerhalb wird nichts gesendet.
/// - Im Ruhezustand läuft nur die stromsparende Überwachung großer Ortswechsel. Erst bei Tempo (≥ 4 m/s) oder einer
///   von iOS erkannten Auto-/Radfahrt beginnt die genaue Ortung; nach 5 Minuten Stillstand endet sie wieder.
/// - iOS kann Moped, Auto und Bus nicht sicher unterscheiden – das steht so auch in der Oberfläche.
@MainActor final class LiveShare: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LiveShare()

    @Published private(set) var friends = false
    @Published private(set) var club = false
    @Published private(set) var everyone = false
    @Published private(set) var zone: CLLocationCoordinate2D?
    @Published private(set) var zoneRadius: Double = 500
    /// true, solange gerade Positionen gesendet werden.
    @Published private(set) var sending = false
    @Published private(set) var insideZone = false
    @Published private(set) var needsAlways = false
    @Published var message: String?

    var enabled: Bool { friends || club || everyone }

    private let manager = CLLocationManager()
    private let activity = CMMotionActivityManager()
    private let functions = Functions.functions(region: "europe-west3")
    private var tracking = false
    private var driving = false
    private var lastMoving = 0.0
    private var probeStarted = 0.0
    private var lastSent = 0.0
    private var inFlight = false
    private var uid: String? { Auth.auth().currentUser?.uid }

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 20
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    private func key(_ name: String) -> String { "liveshare-\(uid ?? "guest")-\(name)" }

    /// Beim App-Start (auch im Hintergrund) und nach dem Anmelden.
    func restore() {
        let store = UserDefaults.standard
        friends = store.bool(forKey: key("friends"))
        club = store.bool(forKey: key("club"))
        everyone = store.bool(forKey: key("everyone"))
        zoneRadius = max(100, store.object(forKey: key("radius")) as? Double ?? 500)
        if let lat = store.object(forKey: key("lat")) as? Double, let lon = store.object(forKey: key("lon")) as? Double {
            zone = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        } else {
            zone = nil
            club = false; everyone = false
        }
        apply()
    }

    func setZone(_ center: CLLocationCoordinate2D, radius: Double) {
        zone = center
        zoneRadius = min(2000, max(100, radius))
        UserDefaults.standard.set(center.latitude, forKey: key("lat"))
        UserDefaults.standard.set(center.longitude, forKey: key("lon"))
        UserDefaults.standard.set(zoneRadius, forKey: key("radius"))
    }

    /// „Meine Clubs“ und „Alle“ gehen nur mit Schutzzone, Freunde auch ohne.
    func set(friends: Bool, club: Bool, everyone: Bool) {
        guard zone != nil || !(club || everyone) else {
            message = featureText("Lege zuerst deine private Zone fest.", "Set your private zone first."); return
        }
        self.friends = friends; self.club = club; self.everyone = everyone
        UserDefaults.standard.set(friends, forKey: key("friends"))
        UserDefaults.standard.set(club, forKey: key("club"))
        UserDefaults.standard.set(everyone, forKey: key("everyone"))
        if enabled && manager.authorizationStatus != .authorizedAlways { manager.requestAlwaysAuthorization() }
        apply()
        // Sofort zurücknehmen, was nicht mehr geteilt werden soll.
        if !enabled { stopRemote() } else { lastSent = 0 }
    }

    /// Abmelden: alles anhalten, ohne die gespeicherten Einstellungen des Kontos zu löschen.
    func suspend() {
        friends = false; club = false; everyone = false; zone = nil
        apply()
    }

    private func apply() {
        needsAlways = enabled && manager.authorizationStatus != .authorizedAlways
        guard enabled, uid != nil, [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) else {
            manager.stopMonitoringSignificantLocationChanges()
            activity.stopActivityUpdates()
            endTracking()
            return
        }
        manager.startMonitoringSignificantLocationChanges()
        if CMMotionActivityManager.isActivityAvailable() {
            activity.startActivityUpdates(to: .main) { [weak self] value in
                guard let value else { return }
                let moving = (value.automotive || value.cycling) && value.confidence != .low
                Task { @MainActor in
                    guard let self else { return }
                    self.driving = moving
                    if moving { self.beginTracking() }
                }
            }
        }
        // Kurz messen, ob gerade schon gefahren wird.
        beginTracking()
    }

    private func beginTracking() {
        guard enabled, AppSwitches.locationEnabled, !tracking else { return }
        tracking = true
        probeStarted = ProcessInfo.processInfo.systemUptime
        lastMoving = 0
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    private func endTracking() {
        if tracking {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
        }
        tracking = false
        if sending { stopRemote() }
    }

    private func stopRemote() {
        sending = false
        Task { _ = try? await functions.httpsCallable("stopLiveSharing").call([:]) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.enabled { self.apply() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let value = locations.last else { return }
        Task { @MainActor in self.handle(value) }
    }

    private func handle(_ value: CLLocation) {
        guard enabled, uid != nil, value.horizontalAccuracy >= 0, value.horizontalAccuracy <= 100, abs(value.timestamp.timeIntervalSinceNow) < 30 else {
            // Ein grober Fix nach einem großen Ortswechsel startet nur die genaue Messung.
            if enabled && !tracking { beginTracking() }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if !tracking { beginTracking() }
        if value.speed >= 4 || (driving && value.speed >= 2) || RideSafetyMonitor.shared.rideActive { lastMoving = now }
        if lastMoving == 0 {
            if now - probeStarted > 90 { endTracking() }
            return
        }
        if now - lastMoving > 300 { endTracking(); return }
        insideZone = false
        // Schutzzone: nichts senden und eine laufende Freigabe sofort beenden. Die Ungenauigkeit zählt zugunsten der Zone.
        if let zone {
            let distance = value.distance(from: CLLocation(latitude: zone.latitude, longitude: zone.longitude))
            insideZone = distance <= zoneRadius + value.horizontalAccuracy
            if insideZone { if sending { stopRemote() }; return }
        }
        send(value, now: now)
    }

    private func send(_ value: CLLocation, now: TimeInterval) {
        guard !inFlight, now - lastSent >= 10 else { return }
        inFlight = true; lastSent = now
        let data: [String: Any] = [
            "friends": friends, "club": club, "everyone": everyone,
            "location": ["latitude": value.coordinate.latitude, "longitude": value.coordinate.longitude,
                         "accuracy": value.horizontalAccuracy, "capturedAt": value.timestamp.timeIntervalSince1970 * 1000],
        ]
        Task {
            defer { inFlight = false }
            do {
                _ = try await functions.httpsCallable("updateLivePosition").call(data)
                // Wurde inzwischen abgeschaltet, die eben gesendete Position wieder entfernen.
                if !enabled { stopRemote() } else { sending = true; message = nil }
            } catch {
                if (error as NSError).code == FunctionsErrorCode.permissionDenied.rawValue && everyone {
                    set(friends: friends, club: club, everyone: false)
                    message = featureText("„Für alle sichtbar“ gibt es erst ab 18 Jahren.", "“Visible to everyone” is only available from age 18.")
                }
            }
        }
    }
}
