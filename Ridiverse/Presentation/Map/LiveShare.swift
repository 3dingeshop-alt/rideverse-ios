import Foundation
import CoreLocation
import CoreMotion
import FirebaseAuth
import FirebaseFunctions

/// Automatischer Standort während der Fahrt (Server: `live-riders.js`).
///
/// - Innerhalb der privaten Schutzzone wird nichts gesendet. Die Zone steht nur auf diesem Gerät; einzige Ausnahme:
///   Solange „Alle“ läuft, kennt sie auch der Server und setzt sie dort durch.
/// - „Alle“ startet nur über `startEveryone()` (Bestätigung durch Gedrückthalten) und endet mit der Fahrt, spätestens nach 2 Stunden.
/// - Im Ruhezustand läuft nur die stromsparende Überwachung großer Ortswechsel. Erst bei Tempo (≥ 4 m/s) oder einer
///   von iOS erkannten Auto-/Radfahrt beginnt die genaue Ortung; nach 5 Minuten Stillstand endet sie wieder.
/// - iOS kann Moped, Auto und Bus nicht sicher unterscheiden – das steht so auch in der Oberfläche.
@MainActor final class LiveShare: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LiveShare()

    @Published private(set) var friends = false
    @Published private(set) var club = false
    @Published private(set) var everyone = false
    /// Ende der Freigabe „Alle“ (vom Server vorgegeben).
    @Published private(set) var everyoneUntil: Date?
    /// Entscheidet allein der Server. nil = noch nicht bekannt.
    @Published var mayShareWithEveryone: Bool?
    @Published private(set) var zone: CLLocationCoordinate2D?
    @Published private(set) var zoneRadius: Double = 500
    /// true, solange gerade Positionen gesendet werden.
    @Published private(set) var sending = false
    @Published private(set) var insideZone = false
    @Published private(set) var needsAlways = false
    /// „Alle“ ist hier aus, der Server hat das aber noch nicht bestätigt (kein Netz).
    @Published private(set) var stopUnconfirmed = false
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
    /// Gerade für Freunde eingeschaltet: die erste Position geht sofort raus, ohne auf eine Fahrt zu warten.
    private var instantPending = false
    private var inFlight = false
    private var trackingEnded = -60.0
    /// Konto, für das `restore()` schon gelaufen ist.
    private var restoredFor: String?
    /// So lange nach der letzten genauen Ortung misst bloßes Öffnen der Karte nicht erneut.
    private static let probePause: TimeInterval = 180
    private var expiry: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var retryingStop = false
    /// Das Ende des Teilens ist beim Server noch nicht bestätigt.
    @Published private(set) var positionStopPending = false
    /// Entwertet laufende Wiederholungen von `stopRemote`.
    private var remoteStop = 0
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

    /// Beim App-Start (auch im Hintergrund), nach dem Anmelden und beim Öffnen der Karte.
    func restore() {
        let store = UserDefaults.standard
        friends = store.bool(forKey: key("friends"))
        club = store.bool(forKey: key("club"))
        // Der frühere dauerhafte Schalter gilt nicht mehr: „Alle“ braucht jedes Mal eine neue, befristete Bestätigung.
        store.removeObject(forKey: key("everyone"))
        let until = store.double(forKey: key("everyoneUntil"))
        everyoneUntil = until > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: until) : nil
        everyone = everyoneUntil != nil
        zoneRadius = max(100, store.object(forKey: key("radius")) as? Double ?? 500)
        if let lat = store.object(forKey: key("lat")) as? Double, let lon = store.object(forKey: key("lon")) as? Double {
            zone = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        } else {
            zone = nil
            club = false; everyone = false; everyoneUntil = nil
        }
        scheduleExpiry()
        retryPublicStop()
        // Jedes Öffnen der Karte startete sonst 90 Sekunden genaues GPS. Fahrten erkennt weiterhin die Bewegungserkennung
        // von iOS bzw. ein großer Ortswechsel; während einer gestarteten Fahrt wird immer gemessen.
        let recent = restoredFor == uid && ProcessInfo.processInfo.systemUptime - trackingEnded < Self.probePause
        restoredFor = uid
        apply(probe: !recent || RideSafetyMonitor.shared.rideActive)
    }

    func setZone(_ center: CLLocationCoordinate2D, radius: Double) {
        // Der Regler meldet sich auch beim Öffnen der Seite: Unverändertes darf „Alle“ nicht beenden.
        if let zone, zone.latitude == center.latitude, zone.longitude == center.longitude, radius == zoneRadius { return }
        // Der Server kennt noch die alte Zone: „Alle“ endet und braucht mit der neuen Zone eine neue Bestätigung.
        if everyone { stopEveryone(featureText("Zone geändert – „Alle“ ist aus.", "Zone changed – “Everyone” is off.")) }
        zone = center
        zoneRadius = min(2000, max(100, radius))
        UserDefaults.standard.set(center.latitude, forKey: key("lat"))
        UserDefaults.standard.set(center.longitude, forKey: key("lon"))
        UserDefaults.standard.set(zoneRadius, forKey: key("radius"))
    }

    /// „Meine Clubs“ geht nur mit Schutzzone, Freunde auch ohne. „Alle“ läuft getrennt über `startEveryone()`.
    func set(friends: Bool, club: Bool) {
        guard zone != nil || !club else {
            message = featureText("Lege zuerst deine private Zone fest.", "Set your private zone first."); return
        }
        if friends && !self.friends {
            instantPending = true
            // Im Stand kommt sonst kein neuer Messwert: Ortung neu anstoßen.
            if tracking { manager.stopUpdatingLocation(); manager.startUpdatingLocation(); probeStarted = ProcessInfo.processInfo.systemUptime }
        }
        if !friends { instantPending = false }
        self.friends = friends; self.club = club
        UserDefaults.standard.set(friends, forKey: key("friends"))
        UserDefaults.standard.set(club, forKey: key("club"))
        sharingChanged()
    }

    private func sharingChanged() {
        if enabled && manager.authorizationStatus != .authorizedAlways { manager.requestAlwaysAuthorization() }
        apply()
        // Sofort zurücknehmen, was nicht mehr geteilt werden soll.
        if !enabled { stopRemote() } else { lastSent = 0 }
    }

    // MARK: - „Alle“

    /// Erst nach der Bestätigung aufrufen. Der Server prüft Alter, Bestätigung und Zone und gibt das Ende vor.
    func startEveryone() async -> Bool {
        guard let account = uid, let zone else {
            message = featureText("Lege zuerst deine private Zone fest.", "Set your private zone first."); return false
        }
        let data: [String: Any] = ["confirmed": true, "zone": ["latitude": zone.latitude, "longitude": zone.longitude, "radius": zoneRadius]]
        do {
            let result = try await functions.httpsCallable("startPublicSharing").call(data)
            let response = result.data as? [String: Any] ?? [:]
            let until = ((response["publicUntil"] as? NSNumber)?.doubleValue ?? 0) / 1000
            guard uid == account, until > Date().timeIntervalSince1970 else { return false }
            UserDefaults.standard.set(false, forKey: key("everyoneStopPending"))
            UserDefaults.standard.set(until, forKey: key("everyoneUntil"))
            everyoneUntil = Date(timeIntervalSince1970: until)
            everyone = true
            scheduleExpiry()
            // Danach sehen einen wieder die Freunde (steht so in der Bestätigung).
            stopUnconfirmed = false
            set(friends: true, club: club)
            return true
        } catch {
            if (error as NSError).code == FunctionsErrorCode.permissionDenied.rawValue {
                mayShareWithEveryone = false
                message = featureText("„Alle“ ist für dein Konto nicht verfügbar.", "“Everyone” is not available for your account.")
            } else {
                message = featureText("Das hat nicht geklappt. „Alle“ bleibt aus.", "That did not work. “Everyone” stays off.")
            }
            return false
        }
    }

    /// Ein Tipp genügt: wirkt auf dem Gerät sofort; der Server wird benachrichtigt, bis er bestätigt hat.
    func stopEveryone(_ note: String? = nil) {
        endEveryoneLocally()
        UserDefaults.standard.set(true, forKey: key("everyoneStopPending"))
        message = note ?? featureText("„Alle“ ist aus.", "“Everyone” is off.")
        retryPublicStop()
    }

    private func endEveryoneLocally() {
        expiry?.cancel(); expiry = nil
        everyone = false; everyoneUntil = nil
        UserDefaults.standard.removeObject(forKey: key("everyoneUntil"))
        sharingChanged()
    }

    private func retryPublicStop() {
        guard !retryingStop, let account = uid, UserDefaults.standard.bool(forKey: key("everyoneStopPending")) else { return }
        retryingStop = true
        Task {
            defer { retryingStop = false }
            for attempt in 0..<8 {
                // Inzwischen neu bestätigt oder abgemeldet: nichts mehr zurücknehmen.
                guard uid == account, UserDefaults.standard.bool(forKey: key("everyoneStopPending")) else { return }
                do {
                    _ = try await functions.httpsCallable("stopPublicSharing").call([:])
                    if uid == account { UserDefaults.standard.set(false, forKey: key("everyoneStopPending")) }
                    stopUnconfirmed = false
                    return
                } catch {
                    if uid == account { stopUnconfirmed = true }
                    try? await Task.sleep(nanoseconds: UInt64(min(60, 5 * (attempt + 1))) * 1_000_000_000)
                }
            }
        }
    }

    private func scheduleExpiry() {
        expiry?.cancel(); expiry = nil
        guard everyone, let until = everyoneUntil else { return }
        expiry = Task {
            do { try await Task.sleep(nanoseconds: UInt64(max(0, until.timeIntervalSinceNow) * 1_000_000_000)) } catch { return }
            expireIfNeeded()
        }
    }

    private func expireIfNeeded() {
        guard everyone, let until = everyoneUntil, until <= Date() else { return }
        endEveryoneLocally()
        message = featureText("„Alle“ ist abgelaufen – Fremde sehen dich nicht mehr.", "“Everyone” has ended – strangers no longer see you.")
    }

    /// Abmelden: alles anhalten, ohne die gespeicherten Einstellungen des Kontos zu löschen.
    func suspend() {
        expiry?.cancel(); expiry = nil
        friends = false; club = false; everyone = false; everyoneUntil = nil; stopUnconfirmed = false; positionStopPending = false; remoteStop += 1; zone = nil; mayShareWithEveryone = nil
        restoredFor = nil
        apply()
    }

    private func apply(probe: Bool = true) {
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
        if probe { beginTracking() }
    }

    private func beginTracking() {
        guard enabled, AppSwitches.locationEnabled, !tracking else { return }
        tracking = true
        probeStarted = ProcessInfo.processInfo.systemUptime
        lastMoving = 0
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        // Im Stand liefert iOS wegen `distanceFilter` keine Messwerte mehr. Ohne diese Uhr liefe das genaue GPS dann endlos weiter.
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
                guard let self, self.tracking else { return }
                self.expireIfNeeded()
                if RideSafetyMonitor.shared.rideActive { self.lastMoving = ProcessInfo.processInfo.systemUptime }
                _ = self.endIfIdle(now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    /// Beendet die genaue Ortung ohne Fahrt nach 90 Sekunden und nach einer Fahrt nach 5 Minuten Stillstand.
    private func endIfIdle(now: TimeInterval) -> Bool {
        if lastMoving == 0 {
            guard now - probeStarted > 90 else { return false }
            // Ohne Fahrt bleibt die sofort gesendete Position stehen, bis sie beim Server abläuft.
            endTracking(keepRemote: true); return true
        }
        guard now - lastMoving > 300 else { return false }
        endTracking()
        if everyone { stopEveryone(featureText("Fahrt zu Ende – „Alle“ ist aus.", "Ride finished – “Everyone” is off.")) }
        return true
    }

    private func endTracking(keepRemote: Bool = false) {
        watchdog?.cancel(); watchdog = nil
        if tracking {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            trackingEnded = ProcessInfo.processInfo.systemUptime
        }
        tracking = false
        if sending { if keepRemote { sending = false } else { stopRemote() } }
    }

    private func stopRemote() {
        sending = false
        remoteStop += 1
        let token = remoteStop
        guard let account = uid else { return }
        Task {
            // Bis der Server bestätigt: Sonst bliebe die letzte Position nach einem Netzaussetzer für andere sichtbar.
            var attempt = 0
            while true {
                // Inzwischen wird wieder geteilt oder das Konto gewechselt: nichts mehr zurücknehmen.
                guard token == remoteStop, uid == account else { return }
                if (try? await functions.httpsCallable("stopLiveSharing").call([:])) != nil {
                    if token == remoteStop { positionStopPending = false }
                    return
                }
                guard token == remoteStop else { return }
                positionStopPending = true
                try? await Task.sleep(nanoseconds: UInt64(min(60, 5 * (attempt + 1))) * 1_000_000_000)
                attempt += 1
            }
        }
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
        expireIfNeeded()
        // Hauptschalter „Standort“ aus: auch eine laufende Übertragung endet.
        guard AppSwitches.locationEnabled else {
            if everyone { stopEveryone() }
            endTracking(); return
        }
        // Ein noch eingereihter Messwert nach dem Abschalten darf die genaue Ortung nicht gleich wieder starten.
        if !tracking && ProcessInfo.processInfo.systemUptime - trackingEnded < 5 { return }
        guard enabled, uid != nil, value.horizontalAccuracy >= 0, value.horizontalAccuracy <= 100, abs(value.timestamp.timeIntervalSinceNow) < 30 else {
            // Ein grober Fix nach einem großen Ortswechsel startet nur die genaue Messung.
            if enabled && !tracking { beginTracking() }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if !tracking { beginTracking() }
        if value.speed >= 4 || (driving && value.speed >= 2) || RideSafetyMonitor.shared.rideActive { lastMoving = now }
        let instant = instantPending && friends
        if !instant && (endIfIdle(now: now) || lastMoving == 0) { return }
        insideZone = false
        // Schutzzone: nichts senden und eine laufende Freigabe sofort beenden. Die Ungenauigkeit zählt zugunsten der Zone.
        if let zone {
            let distance = value.distance(from: CLLocation(latitude: zone.latitude, longitude: zone.longitude))
            insideZone = distance <= zoneRadius + value.horizontalAccuracy
            if insideZone { if sending { stopRemote() }; return }
        }
        if instant { instantPending = false; lastSent = -60 }
        send(value, now: now)
    }

    private func send(_ value: CLLocation, now: TimeInterval) {
        guard !inFlight, now - lastSent >= 10 else { return }
        inFlight = true; lastSent = now
        remoteStop += 1; positionStopPending = false
        let sentEveryone = everyone
        let data: [String: Any] = [
            "friends": friends, "club": club, "everyone": sentEveryone,
            "location": ["latitude": value.coordinate.latitude, "longitude": value.coordinate.longitude,
                         "accuracy": value.horizontalAccuracy, "capturedAt": value.timestamp.timeIntervalSince1970 * 1000],
        ]
        Task {
            defer { inFlight = false }
            do {
                let result = try await functions.httpsCallable("updateLivePosition").call(data)
                let response = result.data as? [String: Any] ?? [:]
                // Der Server hat „Alle“ beendet (Zeit abgelaufen oder Fahrt unterbrochen).
                if sentEveryone && everyone, let until = (response["publicUntil"] as? NSNumber)?.doubleValue, until == 0 {
                    endEveryoneLocally()
                    message = featureText("„Alle“ ist beendet – Fremde sehen dich nicht mehr.", "“Everyone” has ended – strangers no longer see you.")
                }
                if (response["active"] as? NSNumber)?.boolValue == false { sending = false; return }
                // Wurde inzwischen abgeschaltet, die eben gesendete Position wieder entfernen.
                if !enabled { stopRemote() } else { sending = true }
            } catch {
                if (error as NSError).code == FunctionsErrorCode.permissionDenied.rawValue && sentEveryone && everyone {
                    stopEveryone(featureText("„Alle“ ist für dein Konto nicht verfügbar.", "“Everyone” is not available for your account."))
                }
            }
        }
    }
}
