import Foundation
import CoreLocation
import CoreMotion
import FirebaseAuth
import UserNotifications
import AudioToolbox
import FirebaseFunctions

@MainActor final class SafetyNotificationRouter: ObservableObject {
    static let shared = SafetyNotificationRouter()
    @Published var request = 0
    func open() { request += 1 }
}

@MainActor final class RideSafetyMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RideSafetyMonitor()
    /// `record`: nur aufzeichnen – keine Sturzerkennung, kein SOS.
    enum Mode: Equatable { case ride, record, automatic, alert }
    @Published var recordOnly = false
    private var route: [[Double]] = []
    private var routePoint: CLLocation?
    @Published var status = ""
    @Published var hasAlert = false
    /// Ende des Countdowns (Wandzeit) für das Vollbild mit großer Abbrechen-Schaltfläche; nil = kein Countdown.
    @Published var countdownEndsAt: Date?
    /// true, wenn der laufende Countdown von der Sturzerkennung ausgelöst wurde.
    @Published var countdownIsFall = false
    /// Übermittlungsstand: "" · PENDING (lokal aktiv, Server wird angefragt) · RETRYING · CONFIRMED (Server hat den Alarm registriert).
    @Published var delivery = ""
    @Published var repeatWarning = false
    /// Ob gerade eine Fahrt läuft (sichtbare Statusanzeige im SOS-Tab, auf der SOS-Startseite und im Fahrt-Bereich).
    @Published var rideActive = false
    private let location = CLLocationManager()
    private let motion = CMMotionManager()
    private let api = SafetyViewModel()
    private var recognition = RideRecognition()
    private var pendingMode: Mode?
    private var ownerUid: String?
    private var latest: CLLocation?
    private var previous: CLLocation?
    private var movingSeconds = 0.0
    private var distance = 0.0
    private var rideStartedAt = Date()
    private var maxSpeed = 0.0
    private var rideId: String? { didSet { if rideId != nil && oldValue == nil { rideStartedAt = Date(); maxSpeed = 0;status=featureText("Fahrt aktiv – Standort bleibt auf dem Gerät.","Ride active – location stays on this device.") }; rideActive = rideId != nil; if rideId == nil { rideCheck = nil }; updateOfflineRelay() } }
    private var incidentId: String?
    /// true, sobald der lokale Alarm läuft – unabhängig davon, ob der Server schon geantwortet hat.
    private var localAlert = false
    /// Erhöht sich bei Start/Abbruch; verspätete Serverantworten eines alten Alarms werden verworfen.
    private var alertGeneration = 0
    private var rideAutomatic = false
    private var lastMoving = 0.0
    private var watching = false
    private var automaticAllowed = false
    private var fallDetectionEnabled = false
    private var fallOptIn = false
    /// Lesende Live-Diagnose der laufenden Fahrt (nur Anzeige, keine Wirkung auf die Erkennung). Android: `RideCheck`.
    @Published var rideCheck: RideCheck?
    var motionAvailable: Bool { motion.isDeviceMotionAvailable || motion.isAccelerometerAvailable }
    func setFallDetection(_ enabled: Bool, optIn: Bool? = nil) {
        fallDetectionEnabled = enabled
        if let optIn { fallOptIn = optIn }
        if !enabled { recognition = RideRecognition() }
    }
    private var learnedAverage = 0.0
    private var learnedKey = ""
    private var serverOffset = 0.0
    private var alertEnd = 0.0
    /// Start des lokalen Countdowns (systemUptime); wird dem Server als bereits abgelaufene Zeit gemeldet.
    private var alertStarted = 0.0
    private var dispatchAt = 0.0
    private var uploading = false
    private var requesting = false
    private var lastUpload = 0.0
    private var uploadedFixAt = 0.0
    private var lastUploadAttempt = 0.0
    private var timer: Timer?
    private var running = false
    private var tickTask: Task<Void, Never>?
    override init() {
        super.init(); location.delegate = self
        SOSCancelBridge.handler = { [weak self] in await self?.cancelAlert() }
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.distanceFilter = kCLDistanceFilterNone
        location.pausesLocationUpdatesAutomatically = false
        location.activityType = .otherNavigation
        location.showsBackgroundLocationIndicator = true
        // Wurde die App während der Fahrt beendet, landet der letzte Zwischenstand im Fahrtenbuch.
        Task { @MainActor in RideLog.recoverCheckpoint() }
    }
    private var lastCheckpoint = 0.0
    private var currentRecord: RideRecord { RideRecord(startedAt: rideStartedAt, durationSeconds: movingSeconds, distanceMeters: distance, maxSpeedMps: maxSpeed, route: route) }
    /// Genau einmal je Fahrt ins Fahrtenbuch.
    private func storeRide() {
        guard rideId != nil else { return }
        RideLog.clearCheckpoint()
        RideLog.add(currentRecord)
    }
    private var signedIn: Bool { ownerUid != nil && Auth.auth().currentUser?.uid == ownerUid }
    func begin(mode: Mode) async {
        guard !requesting else { return }; requesting = true; defer { requesting = false }
        ownerUid = Auth.auth().currentUser?.uid
        guard signedIn else { return }
        // Hauptschalter (SOS einrichten): SOS-Funktion aus -> nichts startet; Standort aus -> keine automatische Fahrt-/Sturzerkennung.
        guard AppSwitches.sosEnabled else { status = featureText("Die SOS-Funktion ist ausgeschaltet (SOS einrichten).", "The SOS function is switched off (Set up SOS)."); return }
        if mode != .alert && !AppSwitches.locationEnabled { status = AppSwitches.locationOffText; return }
        // SOS reagiert sofort lokal (Countdown, Warnton, Vollbild); der Server wird parallel angefragt.
        if mode == .alert { startLocalAlert(automatic: false) } else { AlarmAttention.prepareFlash() }
        do {
            if mode == .alert {
                // Nur der Zeitversatz zum Server; der Alarm wartet nicht darauf.
                Task { if let state = try? await api.call("getSafetyStatus") { serverOffset = state.featureNumber("serverNow") / 1000 - Date().timeIntervalSince1970 } }
            } else {
            automaticAllowed = AppSwitches.sosEnabled && AppSwitches.locationEnabled && LocalRideSettings.autoOptIn && LocalRideSettings.count >= 3
            fallDetectionEnabled = LocalRideSettings.fallAllowed
            fallOptIn = LocalRideSettings.fallOptIn
            learnedAverage = LocalRideSettings.average
            if mode == .automatic {
                guard automaticAllowed else { status = featureText("Aktiviere die automatische Erkennung nach drei Lernfahrten.", "Enable automatic detection after three learning rides."); return }
            }
            }
            if mode != .alert && location.authorizationStatus == .notDetermined {
                pendingMode = mode; location.requestWhenInUseAuthorization(); return
            }
            if mode != .alert && location.authorizationStatus != .authorizedAlways && location.authorizationStatus != .authorizedWhenInUse {
                status = featureText("Für die Fahrt wird die Standortberechtigung benötigt.", "Location permission is required for a ride."); return
            }
            if mode == .automatic && location.authorizationStatus != .authorizedAlways {
                pendingMode = mode; location.requestAlwaysAuthorization(); status = featureText("Automatische Fahrterkennung benötigt die bewusst erteilte Hintergrundfreigabe.", "Automatic ride detection requires explicit background permission."); return
            }
            if (mode == .ride || mode == .record) && rideId == nil {
                recordOnly = mode == .record; route = []; routePoint = nil
                rideId = "local-" + UUID().uuidString; rideAutomatic = false; lastMoving = ProcessInfo.processInfo.systemUptime; recognition = RideRecognition(); distance = 0; movingSeconds = 0; previous = nil
            }
            if mode == .automatic { watching = true }
            if location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse {
                if let cached = location.location, cached.horizontalAccuracy >= 0, cached.horizontalAccuracy <= 200, abs(cached.timestamp.timeIntervalSinceNow) < 120 { latest = cached }
                location.allowsBackgroundLocationUpdates = true; location.startUpdatingLocation()
                location.requestLocation()
            }
            if motion.isDeviceMotionAvailable {
                motion.deviceMotionUpdateInterval = 0.02
                motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
                    guard let sample else { return }
                    let x = sample.userAcceleration.x + sample.gravity.x, y = sample.userAcceleration.y + sample.gravity.y, z = sample.userAcceleration.z + sample.gravity.z
                    let m = sqrt(x*x + y*y + z*z)
                    Task { @MainActor in if m > 0 { self?.recognition.motion(at: sample.timestamp, g: m, ux: x/m, uy: y/m, uz: z/m) } }
                }
            } else if motion.isAccelerometerAvailable {
                motion.accelerometerUpdateInterval = 0.02
                motion.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
                    guard let sample else { return }
                    let a = sample.acceleration
                    let m = sqrt(a.x*a.x + a.y*a.y + a.z*a.z)
                    Task { @MainActor in if m > 0 { self?.recognition.motion(at: sample.timestamp, g: m, ux: a.x/m, uy: a.y/m, uz: a.z/m) } }
                }
            }
            running = true
            if mode != .alert { status = mode == .automatic ? featureText("Automatischer Start bereit · wartet auf Fahrt","Automatic start ready · waiting for a ride") : featureText("Fahrt aktiv – Standort bleibt auf dem Gerät.", "Ride active – location stays on this device.") }
            startTimer()
            RideLiveActivity.update(speed:rideCheck?.speedKmh,status:status,active:rideId != nil || watching)
        } catch { status = featureText(error.localizedDescription, "The safety feature could not start.") }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let mode = pendingMode else { return }
        if manager.authorizationStatus == .authorizedAlways || (mode != .automatic && manager.authorizationStatus == .authorizedWhenInUse) {
            pendingMode = nil; Task { await begin(mode: mode) }
        } else if manager.authorizationStatus == .denied { pendingMode = nil; status = featureText("Standortfreigabe abgelehnt.", "Location permission denied.") }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { status = featureText("GPS derzeit nicht verfügbar. ", "GPS is currently unavailable. ") + error.localizedDescription }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations values: [CLLocation]) {
        guard signedIn else { stopLocal(); return }
        guard let value = values.last, value.horizontalAccuracy >= 0, value.horizontalAccuracy <= 200, abs(value.timestamp.timeIntervalSinceNow) < 120 else { return }
        latest = value
        if rideId != nil, value.speed > 1.5 { lastMoving = ProcessInfo.processInfo.systemUptime }
        if rideId != nil {
            // Höchstgeschwindigkeit nur aus genauen GPS-Fixes mit plausibler Geschwindigkeit (≤ 55 m/s), damit Ausreißer sie nicht verfälschen.
            if value.speed >= 0, value.speed <= 55, value.horizontalAccuracy <= 30 { maxSpeed = max(maxSpeed, value.speed) }
            if let previous { let seconds = value.timestamp.timeIntervalSince(previous.timestamp), meters = value.distance(from: previous)
                if seconds >= 1, seconds <= 30, meters / seconds >= 1, meters / seconds <= 55, value.horizontalAccuracy <= 30, previous.horizontalAccuracy <= 30 { distance += meters; movingSeconds += seconds }
            }
            previous = value
            // Routenpunkte mit Abstand, damit auch lange Fahrten klein bleiben.
            if value.horizontalAccuracy <= 40, routePoint.map({ value.distance(from: $0) >= 25 }) ?? true {
                routePoint = value
                route.append([value.coordinate.latitude, value.coordinate.longitude])
                if route.count > 1200 { route = route.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element } }
            }
        }
        let capturedAt = ProcessInfo.processInfo.systemUptime + value.timestamp.timeIntervalSinceNow
        let auto = recognition.fix(at: capturedAt, speed: value.speed, accuracy: value.horizontalAccuracy, learnedAverage: learnedAverage)
        if watching && automaticAllowed && rideId == nil && auto && !requesting {
            recordOnly = false; route = []; routePoint = nil
            rideId = "local-" + UUID().uuidString; rideAutomatic = true; lastMoving = ProcessInfo.processInfo.systemUptime; recognition = RideRecognition(); distance = 0; movingSeconds = 0; previous = nil
        }
        if timer == nil { startTimer() }
        // A delivered background location fix also advances local detection, independently of networking.
        if tickTask==nil {tickTask=Task{await tick();tickTask=nil}}
    }
    private func coordinate() -> [String: Any]? {
        guard let latest, abs(latest.timestamp.timeIntervalSinceNow) <= 120, latest.horizontalAccuracy <= 200 else { return nil }
        return ["latitude":latest.coordinate.latitude,"longitude":latest.coordinate.longitude,"accuracy":latest.horizontalAccuracy,"capturedAt":(latest.timestamp.timeIntervalSince1970 + serverOffset)*1000]
    }
    /// Startet den Alarm lokal und sofort; die Serveranfrage läuft parallel in submitAlert.
    private func startLocalAlert(automatic: Bool) {
        guard !localAlert, signedIn else { return }
        localAlert = true; alertGeneration += 1
        repeatWarning = false
        let generation = alertGeneration
        let now = ProcessInfo.processInfo.systemUptime
        // Abbruchfrist: 60 s beim SOS-Knopf, 30 s bei erkanntem Sturz. Maßgeblich ist der Server, sobald er antwortet.
        let countdown: TimeInterval = automatic ? 30 : 60
        alertStarted = now; dispatchAt = now + countdown; alertEnd = now + 7200
        hasAlert = true; countdownIsFall = automatic; countdownEndsAt = Date().addingTimeInterval(countdown); delivery = "PENDING"
        CountdownAudio.shared.start(key:"caller", seconds:countdown)
        AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
        status = featureText("SOS läuft – Übermittlung wird gestartet. Jetzt abbrechen, wenn es dir gut geht.", "SOS running – submitting now. Cancel if you are safe.")
        let content = UNMutableNotificationContent(); content.title = "RideVerse SOS"; content.body = automatic
            ? featureText("Möglicher Notfall: Du hast 30 Sekunden zum Abbrechen. Öffne RideVerse und tippe auf „Mir geht’s gut“.", "Possible incident: you have 30 seconds to cancel. Open RideVerse and tap I am safe.")
            : featureText("Möglicher Notfall: Du hast 60 Sekunden zum Abbrechen. Öffne RideVerse und tippe auf „Mir geht’s gut“.", "Possible incident: you have 60 seconds to cancel. Open RideVerse and tap I am safe."); content.sound = .default; content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"rideverse-safety-alert",content:content,trigger:nil))
        SOSLiveActivity.sync(endsAt: countdownEndsAt, isFall: automatic)
        startTimer()
        Task { await submitAlert(generation: generation, automatic: automatic) }
    }
    private func isDefinitive(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: nsError.code) else { return false }
        return [.permissionDenied, .failedPrecondition, .invalidArgument, .unauthenticated, .resourceExhausted].contains(code)
    }
    /// Server-Alarm mit Wiederholungen. Der Server legt je Konto höchstens einen aktiven Alarm an (idempotent), Wiederholungen
    /// erzeugen also keine doppelten Alarme. Nach einem Abbruch wird eine verspätete Antwort nie wieder aktiviert.
    private func submitAlert(generation: Int, automatic: Bool) async {
        var attempt = 0
        while generation == alertGeneration {
            do {
                var data: [String: Any] = ["shareLocationImmediately":true,"automatic":automatic,"localElapsedMs":max(0,(ProcessInfo.processInfo.systemUptime - alertStarted)*1000)]; if let coordinate = coordinate() { data["location"] = coordinate }
                let response = try await api.call("triggerSafetyAlert", data)
                let id = response.featureString("incidentId")
                if generation != alertGeneration { if !localAlert, !id.isEmpty { _ = await stopRemote(id) }; return }
                incidentId = id; delivery = "CONFIRMED"
                lastUpload = 0; uploadedFixAt = 0; lastUploadAttempt = 0
                repeatWarning = response.featureBool("repeatWarning")
                OfflineSOS.shared.clearOwnAlert()
                let now = ProcessInfo.processInfo.systemUptime
                let serverNow = response.featureNumber("serverNow") > 0 ? response.featureNumber("serverNow") : (Date().timeIntervalSince1970 + serverOffset) * 1000
                dispatchAt = now + max(0,(response.featureNumber("dispatchAt") - serverNow)/1000)
                alertEnd = now + max(0,(response.featureNumber("endsAt") - serverNow)/1000)
                countdownEndsAt = Date().addingTimeInterval(max(0,dispatchAt-now))
                status = featureText("SOS beim Server registriert – Kontakte werden nach dem Countdown benachrichtigt.", "SOS registered on the server – contacts are notified after the countdown.")
                return
            } catch {
                if generation != alertGeneration { return }
                if isDefinitive(error) {
                    localAlert = false; alertGeneration += 1; incidentId = nil; hasAlert = false; countdownEndsAt = nil; delivery = ""
                    CountdownAudio.shared.stop(key:"caller")
                    status = featureText("SOS konnte nicht ausgelöst werden: ", "SOS could not be triggered: ") + error.localizedDescription + featureText(" Bei Gefahr 112 rufen.", " Call emergency services if in danger.")
                    if rideId == nil && !watching { stopLocal() }
                    return
                }
                delivery = "RETRYING"
                status = featureText("Keine Verbindung – SOS NICHT beim Server registriert. Wiederholung läuft. Bei Gefahr 112 rufen.", "No connection – SOS NOT registered on the server. Retrying. Call emergency services if in danger.")
                try? await Task.sleep(nanoseconds: UInt64(min(8, 2 << min(attempt, 2))) * 1_000_000_000); attempt += 1
            }
        }
    }
    /// Beendet einen Server-Alarm mit Wiederholungen; ohne bekannte ID wird der aktive Alarm erst nachgeschlagen.
    private func stopRemote(_ knownId: String?) async -> Bool {
        for attempt in 0..<6 {
            do {
                var id = knownId
                if id == nil {
                    let state = try await api.call("getSafetyStatus")
                    let found = state.featureRecord("incident").featureString("id")
                    if found.isEmpty { return true }
                    id = found
                }
                _ = try await api.call("stopSafetyAlert", ["incidentId": id ?? ""])
                return true
            } catch {
                if isDefinitive(error) { return true }
                try? await Task.sleep(nanoseconds: UInt64(min(8, 2 << min(attempt, 2))) * 1_000_000_000)
            }
        }
        return false
    }
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in guard let self, self.tickTask == nil else { return }; self.tickTask = Task { await self.tick(); self.tickTask = nil } }
        }
    }
    private func tick() async {
        guard signedIn else { stopLocal(); return }
        let now = ProcessInfo.processInfo.systemUptime
        updateOfflineRelay()
        if rideId != nil && now - lastCheckpoint >= 30 { lastCheckpoint = now; RideLog.saveCheckpoint(currentRecord) }
        if localAlert {
            if now >= alertEnd {
                await cancelAlert()
                status = featureText("Standortfreigabe abgelaufen.", "Location sharing expired.")
                return
            }
            let remaining = Int(max(0,dispatchAt-now))
            let confirmed = delivery == "CONFIRMED"
            if remaining > 0 { status = "SOS: \(remaining) s · " + (confirmed ? "" : featureText("noch nicht beim Server · ", "not on server yet · ")) + featureText("Mir geht’s gut zum Abbrechen", "Tap I am safe to cancel") }
            else {
                status = confirmed ? featureText("Standortfreigabe aktiv – Versandstatus in der App prüfen.", "Location sharing active – check email submission status in the app.") : OfflineSOS.shared.broadcasting ? featureText("Kein Netz – verschlüsseltes SOS wird per Bluetooth weitergegeben. Noch keine Serverbestätigung. Bei Gefahr 112 rufen.", "No signal – encrypted SOS is being relayed by Bluetooth. No server confirmation yet. Call emergency services if in danger.") : featureText("SOS NICHT übermittelt – Verbindung prüfen, Wiederholung läuft. Bei Gefahr 112 rufen.", "SOS NOT submitted – check connection, retrying. Call emergency services if in danger.")
                CountdownAudio.shared.stop(key:"caller"); countdownEndsAt = nil
            }
            if remaining > 0 && remaining % 10 == 0 { AudioServicesPlayAlertSound(kSystemSoundID_Vibrate) }
            if let id = incidentId, (lastUpload == 0 || now - lastUpload >= 15), now - lastUploadAttempt >= 3, !uploading, let coordinate = coordinate(), let captured = coordinate["capturedAt"] as? Double, captured > uploadedFixAt {
                uploading = true; lastUploadAttempt = now
                let generation=alertGeneration
                Task { defer{uploading=false}
                    if let response = try? await api.call("updateSafetyLocation", ["incidentId":id,"location":coordinate]),generation==alertGeneration,incidentId==id {
                        lastUpload = ProcessInfo.processInfo.systemUptime; uploadedFixAt = captured
                        if !response.featureBool("active") { localAlert = false; alertGeneration += 1; incidentId = nil; hasAlert = false; countdownEndsAt = nil; delivery = ""; CountdownAudio.shared.stop(key:"caller")
                            // Ohne Fahrt gibt es nichts mehr zu messen: GPS und Sensor aus.
                            if rideId == nil && !watching { stopLocal() }
                        }
                    }
                }
            }
        } else if rideId != nil && rideAutomatic && now - lastMoving > 600 {
            // Fahrtende: automatisch gestartete Fahrt, seit 10 Minuten keine Bewegung.
            await finish(keepWatching:watching && automaticAllowed)
        } else if rideId != nil && !recordOnly && fallDetectionEnabled && motionAvailable && recognition.possibleFall(at:now) { startLocalAlert(automatic:true) }
        publishRideCheck(now: now)
        RideLiveActivity.update(speed:rideCheck?.speedKmh,status:status,active:rideId != nil || watching)
        SOSLiveActivity.sync(endsAt: countdownEndsAt, isFall: countdownIsFall)
    }

    private func updateOfflineRelay() {
        let fix = latest.flatMap { value -> RelayPacket.Location? in
            guard value.horizontalAccuracy >= 0, value.horizontalAccuracy <= 200,
                  Date().timeIntervalSince(value.timestamp) >= 0, Date().timeIntervalSince(value.timestamp) <= RelayPacket.ttl else { return nil }
            return RelayPacket.Location(latitude: value.coordinate.latitude, longitude: value.coordinate.longitude,
                                        accuracyMeters: value.horizontalAccuracy, capturedAt: value.timestamp)
        }
        OfflineSOS.shared.updateAlert(due: localAlert && ProcessInfo.processInfo.systemUptime >= dispatchAt && delivery != "CONFIRMED",
                                      automatic: countdownIsFall, location: fix, riding: rideId != nil && !recordOnly)
    }

    private func publishRideCheck(now: TimeInterval) {
        guard rideId != nil else { if rideCheck != nil { rideCheck = nil }; return }
        let fresh = latest.flatMap { abs($0.timestamp.timeIntervalSinceNow) <= 10 && $0.speed >= 0 ? $0 : nil }
        rideCheck = RideCheck(
            fallActive: !recordOnly && fallDetectionEnabled && motionAvailable,
            reason: !motionAvailable ? .noSensor : !fallOptIn ? .optInOff : !fallDetectionEnabled ? .globallyOff : nil,
            speedKmh: fresh.map { $0.speed * 3.6 },
            accuracyMeters: latest?.horizontalAccuracy,
            travelReady: recognition.travelReady(at: now),
            diagnostics: recognition.diagnostics(at: now)
        )
    }
    /// Abbrechen wirkt sofort lokal; die Beendigung auf dem Server läuft danach mit Wiederholungen.
    func cancelAlert() async {
        let id = incidentId, had = localAlert
        localAlert = false; alertGeneration += 1; incidentId = nil
        OfflineSOS.shared.cancelOwnAlert()
        hasAlert = false; countdownEndsAt = nil; delivery = ""; CountdownAudio.shared.stop(key:"caller")
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
        SOSLiveActivity.sync(endsAt: nil, isFall: false)
        guard had || id != nil else { return }
        status = featureText("Sicherheitsmeldung wird beendet …", "Ending safety alert …")
        let done = await stopRemote(id)
        status = done ? featureText("Sicherheitsmeldung beendet.", "Safety alert ended.") : featureText("Lokal beendet, aber der Server konnte nicht erreicht werden. Bitte erneut „Mir geht’s gut“ wählen.", "Ended locally, but the server could not be reached. Please tap I am safe again.")
        if rideId == nil && !watching && !localAlert { stopLocal() }
    }
    func finish(keepWatching:Bool=false) async {
        if localAlert { await cancelAlert() }
        if rideId != nil && !recordOnly { LocalRideSettings.learn(seconds:movingSeconds,meters:distance) }
        if keepWatching {
            storeRide()
            rideId=nil;rideCheck=nil;previous=nil;recognition=RideRecognition();distance=0;movingSeconds=0
            status=featureText("Automatischer Start bereit · wartet auf Fahrt","Automatic start ready · waiting for a ride")
            RideLiveActivity.update(speed:nil,status:status,active:true)
        }else{stopLocal()}
    }
    func disableAutomatic() { watching = false; if rideId == nil && !localAlert { stopLocal() } }
    func stopLocal() {
        storeRide()
        RideLiveActivity.end()
        recordOnly = false; route = []; routePoint = nil
        CountdownAudio.shared.stop(key:"caller")
        timer?.invalidate(); timer = nil; motion.stopDeviceMotionUpdates(); motion.stopAccelerometerUpdates(); location.stopUpdatingLocation(); location.allowsBackgroundLocationUpdates = false
        recognition = RideRecognition()
        latest = nil; previous = nil; running = false; rideId = nil; incidentId = nil; localAlert = false; alertGeneration += 1; delivery = ""; rideAutomatic = false; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller"); watching = false; pendingMode = nil
        updateOfflineRelay()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
    }
}
