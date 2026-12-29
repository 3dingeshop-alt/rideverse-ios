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
    /// Der Server antwortet, nimmt das SOS aber nicht an (statt: kein Netz).
    @Published private(set) var serverTrouble = false
    /// Wichtiges Ergebnis, das als Vollbild stehen bleibt, bis es bestätigt wird.
    enum Notice: Equatable {
        /// SOS war gar nicht möglich (z. B. kein bestätigter Kontakt).
        case blocked(String)
        /// Hier beendet, vom Server aber noch nicht bestätigt.
        case stopUnconfirmed
    }
    @Published var notice: Notice?
    /// Vor dem letzten Beenden der App lief ein SOS; der Nutzer entscheidet, ob es weitergeht.
    @Published private(set) var resumable: SOSActiveRecord?
    /// Hier beendet, vom Server aber noch nicht bestätigt.
    @Published private(set) var stopUnconfirmed = false
    /// Ein Abbruch ist unterwegs. Die Anzeige des alten Alarms verschwindet sofort; gesendet wird im Hintergrund weiter.
    @Published private(set) var stopping = false
    private var cancelledIncident: String?
    /// Diesen Alarm hat der Nutzer hier schon beendet: nicht noch einmal nach dem Beenden fragen.
    func isEnding(_ id: String) -> Bool { !id.isEmpty && !localAlert && (stopping || id == cancelledIncident || id == stoppedIncident) }
    private var resuming: SOSActiveRecord?
    private var stopToken = 0
    private var stopCalling = false
    /// Zuletzt beim Server beendeter Alarm: Diese Nummer zählt nie als neuer Alarm.
    private var stoppedIncident: String?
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
    private var rideId: String? { didSet { if rideId != nil && oldValue == nil { rideStartedAt = Date(); maxSpeed = 0;status=featureText("Fahrt aktiv – Standort bleibt auf dem Gerät.","Ride active – location stays on this device.") }; rideActive = rideId != nil; if rideId == nil { rideCheck = nil }; updateMotionSensor(); updateOfflineRelay() } }
    private var incidentId: String?
    /// true, sobald der lokale Alarm läuft – unabhängig davon, ob der Server schon geantwortet hat.
    private var localAlert = false
    /// Erhöht sich bei Start/Abbruch; verspätete Serverantworten eines alten Alarms werden verworfen.
    private var alertGeneration = 0
    private var rideAutomatic = false
    private var lastMoving = 0.0
    private var watching = false { didSet { if watching != oldValue { updateMotionSensor() } } }
    /// Eingestellter Messabstand des Bewegungssensors; nil = aus.
    private var motionInterval: TimeInterval?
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
        updateMotionSensor()
    }
    /// Der Bewegungssensor misst nur so schnell, wie es gerade nötig ist: 50-mal je Sekunde für die Sturzerkennung,
    /// 5-mal für Fahrtstatus und automatischen Fahrtbeginn, sonst (nur aufzeichnen, SOS ohne Fahrt) gar nicht.
    private func updateMotionSensor() {
        let riding = rideId != nil && !recordOnly
        let wanted: TimeInterval? = riding ? (fallDetectionEnabled ? 0.02 : 0.2) : rideId == nil && watching ? 0.2 : nil
        guard wanted != motionInterval else { return }
        motionInterval = wanted
        motion.stopDeviceMotionUpdates(); motion.stopAccelerometerUpdates()
        guard let wanted else { return }
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = wanted
            motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
                guard let sample else { return }
                let x = sample.userAcceleration.x + sample.gravity.x, y = sample.userAcceleration.y + sample.gravity.y, z = sample.userAcceleration.z + sample.gravity.z
                let m = sqrt(x*x + y*y + z*z)
                Task { @MainActor in if m > 0 { self?.recognition.motion(at: sample.timestamp, g: m, ux: x/m, uy: y/m, uz: z/m) } }
            }
        } else if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = wanted
            motion.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
                guard let sample else { return }
                let a = sample.acceleration
                let m = sqrt(a.x*a.x + a.y*a.y + a.z*a.z)
                Task { @MainActor in if m > 0 { self?.recognition.motion(at: sample.timestamp, g: m, ux: a.x/m, uy: a.y/m, uz: a.z/m) } }
            }
        }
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
        if mode == .alert { startLocalAlert(automatic: resuming?.automatic ?? false, resuming: resuming) } else { AlarmAttention.prepareFlash() }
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
            updateMotionSensor()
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
    /// `resuming`: ein SOS, das vor einem App-Neustart lief; die schon vergangene Zeit zählt mit.
    private func startLocalAlert(automatic: Bool, resuming: SOSActiveRecord? = nil) {
        guard !localAlert, signedIn else { return }
        localAlert = true; alertGeneration += 1
        repeatWarning = false
        notice = nil; resumable = nil; serverTrouble = false
        dropPendingStop()
        let startedAt = resuming?.startedAt ?? Date()
        if let uid = ownerUid { SOSStore.active = SOSActiveRecord(uid: uid, startedAt: startedAt, automatic: automatic, incidentId: resuming?.incidentId) }
        let generation = alertGeneration
        let now = ProcessInfo.processInfo.systemUptime
        // Abbruchfrist: 60 s beim SOS-Knopf, 30 s bei erkanntem Sturz. Maßgeblich ist der Server, sobald er antwortet.
        let countdown: TimeInterval = automatic ? 30 : 60
        alertStarted = now - max(0, Date().timeIntervalSince(startedAt))
        dispatchAt = alertStarted + countdown; alertEnd = alertStarted + SOSActiveRecord.lifetime
        let remaining = dispatchAt - now
        hasAlert = true; countdownIsFall = automatic; countdownEndsAt = remaining > 0 ? Date().addingTimeInterval(remaining) : nil; delivery = "PENDING"
        if remaining > 0 {
            CountdownAudio.shared.start(key:"caller", seconds:remaining)
            AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
        }
        status = featureText("SOS läuft – Übermittlung wird gestartet. Jetzt abbrechen, wenn es dir gut geht.", "SOS running – submitting now. Cancel if you are safe.")
        let content = UNMutableNotificationContent(); content.title = "RideVerse SOS"; content.body = automatic
            ? featureText("Möglicher Notfall: Du hast 30 Sekunden zum Abbrechen. Öffne RideVerse und tippe auf „Mir geht’s gut“.", "Possible incident: you have 30 seconds to cancel. Open RideVerse and tap I am safe.")
            : featureText("Möglicher Notfall: Du hast 60 Sekunden zum Abbrechen. Öffne RideVerse und tippe auf „Mir geht’s gut“.", "Possible incident: you have 60 seconds to cancel. Open RideVerse and tap I am safe."); content.sound = .default; content.interruptionLevel = .timeSensitive
        if resuming == nil { UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"rideverse-safety-alert",content:content,trigger:nil)) }
        SOSLiveActivity.sync(endsAt: countdownEndsAt, isFall: automatic)
        startTimer()
        Task { await submitAlert(generation: generation, automatic: automatic, known: resuming?.incidentId) }
    }
    /// Server-Alarm mit Wiederholungen. Der Server legt je Konto höchstens einen aktiven Alarm an (idempotent), Wiederholungen
    /// erzeugen also keine doppelten Alarme. Nach einem Abbruch wird eine verspätete Antwort nie wieder aktiviert.
    /// `known`: Nummer eines schon bestätigten Alarms. Dann wird nur nachgesehen, ob er noch läuft, und kein neuer angelegt.
    private func submitAlert(generation: Int, automatic: Bool, known: String? = nil) async {
        // Ein gerade laufender Abbruch des vorigen Alarms darf diesen nicht mehr treffen.
        for _ in 0..<10 where stopCalling { try? await Task.sleep(nanoseconds: 500_000_000) }
        var attempt = 0
        while generation == alertGeneration {
            do {
                let response: [String: Any]
                if let known {
                    let state = try await api.call("getSafetyStatus")
                    var running = state.featureRecord("incident")
                    guard generation == alertGeneration else { return }
                    guard running.featureString("id") == known else {
                        endLocalAlert()
                        status = featureText("Dieses SOS ist beim Server schon beendet.", "This SOS has already ended on the server.")
                        if rideId == nil && !watching { stopLocal() }
                        return
                    }
                    running["incidentId"] = known; running["serverNow"] = state["serverNow"]
                    response = running
                } else {
                    var data: [String: Any] = ["shareLocationImmediately":true,"automatic":automatic,"localElapsedMs":max(0,(ProcessInfo.processInfo.systemUptime - alertStarted)*1000)]; if let coordinate = coordinate() { data["location"] = coordinate }
                    response = try await api.call("triggerSafetyAlert", data)
                }
                let id = response.featureString("incidentId")
                if generation != alertGeneration { if !localAlert, !id.isEmpty { queueStop(id) }; return }
                // Der Abbruch des vorigen Alarms kam dazwischen: gleich einen neuen anlegen.
                if known == nil, id == stoppedIncident { continue }
                incidentId = id; delivery = "CONFIRMED"; serverTrouble = false
                SOSStore.active?.incidentId = id
                lastUpload = 0; uploadedFixAt = 0; lastUploadAttempt = 0
                repeatWarning = response.featureBool("repeatWarning")
                OfflineSOS.shared.clearOwnAlert()
                let now = ProcessInfo.processInfo.systemUptime
                let serverNow = response.featureNumber("serverNow") > 0 ? response.featureNumber("serverNow") : (Date().timeIntervalSince1970 + serverOffset) * 1000
                dispatchAt = now + max(0,(response.featureNumber("dispatchAt") - serverNow)/1000)
                alertEnd = now + max(0,(response.featureNumber("endsAt") - serverNow)/1000)
                countdownEndsAt = dispatchAt > now ? Date().addingTimeInterval(dispatchAt-now) : nil
                status = featureText("SOS beim Server registriert – Kontakte werden nach dem Countdown benachrichtigt.", "SOS registered on the server – contacts are notified after the countdown.")
                return
            } catch {
                if generation != alertGeneration { return }
                let failure = error as NSError
                let fromServer = failure.domain == FunctionsErrorDomain
                if known == nil && fromServer && SOSFailure.endsAlert(code: failure.code) {
                    endLocalAlert()
                    status = featureText("SOS konnte nicht ausgelöst werden: ", "SOS could not be triggered: ") + error.localizedDescription + featureText(" Bei Gefahr 112 rufen.", " Call emergency services if in danger.")
                    notice = .blocked(error.localizedDescription)
                    if rideId == nil && !watching { stopLocal() }
                    return
                }
                serverTrouble = fromServer && SOSFailure.isServerTrouble(code: failure.code)
                delivery = "RETRYING"
                status = retryText
                try? await Task.sleep(nanoseconds: UInt64(SOSFailure.delay(afterAttempt: attempt) * 1_000_000_000)); attempt += 1
            }
        }
    }

    /// Ehrlicher Stand, solange der Server den Alarm nicht bestätigt hat.
    var retryText: String {
        serverTrouble
            ? featureText("Der Server nimmt das SOS gerade nicht an. Es wird weiter versucht. Bei Gefahr 112 rufen.", "The server is not accepting the SOS right now. Still trying. Call emergency services if in danger.")
            : featureText("Keine Verbindung – SOS ist noch NICHT beim Server. Wiederholung läuft. Bei Gefahr 112 rufen.", "No connection – SOS is NOT on the server yet. Retrying. Call emergency services if in danger.")
    }

    /// Alarm auf diesem Gerät beenden. Dem Server sagt das `queueStop`.
    private func endLocalAlert() {
        localAlert = false; alertGeneration += 1; incidentId = nil
        hasAlert = false; countdownEndsAt = nil; delivery = ""; serverTrouble = false
        SOSStore.active = nil
        CountdownAudio.shared.stop(key:"caller")
        SOSLiveActivity.sync(endsAt: nil, isFall: false)
    }

    // MARK: - Abbruch beim Server

    /// Der Abbruch wird gemerkt und so lange gesendet, bis der Server ihn bestätigt – auch nach einem Neustart der App.
    private func queueStop(_ id: String?) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        cancelledIncident = id
        SOSStore.stop = SOSStopRecord(uid: uid, incidentId: id, requestedAt: Date())
        runPendingStop()
    }

    /// Ein neues SOS hat Vorrang: Ein alter Abbruch dürfte es sonst mit beenden (der Server führt je Konto nur einen Alarm).
    private func dropPendingStop() {
        stopToken += 1
        SOSStore.stop = nil
        stopUnconfirmed = false; stopping = false; cancelledIncident = nil
    }

    private func runPendingStop() {
        stopToken += 1
        let token = stopToken
        guard let record = SOSStore.stop, record.uid == Auth.auth().currentUser?.uid else { return }
        stopping = true
        Task {
            var attempt = 0
            while token == stopToken, record.uid == Auth.auth().currentUser?.uid {
                var settled = record.isExpired(now: Date())
                if !settled { settled = await settleStop(record.incidentId, token: token) }
                guard token == stopToken else { return }
                if settled {
                    SOSStore.stop = nil; stopUnconfirmed = false; stopping = false
                    if notice == .stopUnconfirmed { notice = nil }
                    if !localAlert { status = featureText("Sicherheitsmeldung beendet.", "Safety alert ended.") }
                    return
                }
                stopUnconfirmed = true
                try? await Task.sleep(nanoseconds: UInt64(SOSFailure.delay(afterAttempt: attempt) * 1_000_000_000)); attempt += 1
            }
            // Inzwischen ist ein anderes Konto angemeldet.
            if token == stopToken { stopping = false }
        }
    }

    /// true, wenn beim Server sicher kein Alarm mehr läuft, den dieser Abbruch meint.
    private func settleStop(_ known: String?, token: Int) async -> Bool {
        if let known, await sendStop(known) { return true }
        guard token == stopToken, let state = try? await api.call("getSafetyStatus") else { return false }
        let active = state.featureRecord("incident").featureString("id")
        if active.isEmpty || (known != nil && active != known) { return true }
        guard known == nil, token == stopToken else { return false }
        return await sendStop(active)
    }

    private func sendStop(_ id: String) async -> Bool {
        stopCalling = true; defer { stopCalling = false }
        guard (try? await api.call("stopSafetyAlert", ["incidentId": id])) != nil else { return false }
        stoppedIncident = id
        // Inzwischen läuft ein neues SOS, und der Server hatte ihm noch den alten Alarm zugeordnet: neu anlegen.
        if localAlert, incidentId == id {
            alertGeneration += 1; incidentId = nil; delivery = "PENDING"
            SOSStore.active?.incidentId = nil
            let generation = alertGeneration, automatic = countdownIsFall
            Task { await submitAlert(generation: generation, automatic: automatic) }
        }
        return true
    }

    // MARK: - Nach einem Neustart

    /// Beim Start und nach dem Anmelden: offenen Abbruch weiter senden und ein unterbrochenes SOS anbieten.
    func restoreAfterLaunch() {
        guard !localAlert, let uid = Auth.auth().currentUser?.uid else { return }
        if SOSStore.stop != nil { runPendingStop() }
        guard let record = SOSStore.active, record.uid == uid else { return }
        if record.isCurrent(uid: uid, now: Date()) { resumable = record } else { SOSStore.active = nil }
    }

    func resumeAlert() async {
        guard let record = resumable else { return }
        resumable = nil
        guard !localAlert else { return }
        resuming = record
        await begin(mode: .alert)
        resuming = nil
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
                        if !response.featureBool("active") { endLocalAlert()
                            // Ohne Fahrt gibt es nichts mehr zu messen: GPS und Sensor aus.
                            if rideId == nil && !watching { stopLocal() }
                        }
                    }
                }
            }
        } else if rideId != nil && now - lastMoving > (rideAutomatic ? 600 : 7200) {
            // Fahrtende ohne Bewegung: automatisch gestartet nach 10 Minuten, selbst gestartet nach zwei Stunden (wie Android).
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
        var id = incidentId, had = localAlert
        // Abbruch, bevor ein unterbrochenes SOS fortgesetzt wurde (z. B. vom Sperrbildschirm nach einem Neustart).
        if !had, let record = SOSStore.active, record.uid == Auth.auth().currentUser?.uid { id = record.incidentId; had = true }
        resumable = nil
        OfflineSOS.shared.cancelOwnAlert()
        endLocalAlert()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
        guard had || id != nil else { return }
        status = featureText("Sicherheitsmeldung wird beendet …", "Ending safety alert …")
        queueStop(id)
        for _ in 0..<24 {
            if SOSStore.stop == nil || localAlert { break }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard !localAlert else { return }
        if SOSStore.stop != nil { status = Self.stopUnconfirmedText; notice = .stopUnconfirmed }
        if rideId == nil && !watching { stopLocal() }
    }
    static var stopUnconfirmedText: String {
        featureText("Hier beendet, aber der Server weiß es noch nicht. Die App versucht es weiter. Sag deinen Kontakten am besten selbst Bescheid.", "Ended here, but the server does not know yet. The app keeps trying. Best tell your contacts yourself.")
    }
    func finish(keepWatching:Bool=false) async {
        if rideId != nil && !recordOnly { LocalRideSettings.learn(seconds:movingSeconds,meters:distance) }
        if localAlert {
            // Ein laufendes SOS bleibt bestehen; es endet nur über „Mir geht’s gut“, den Ablauf oder den Server (wie Android).
            storeRide()
            rideId=nil;previous=nil;recognition=RideRecognition();distance=0;movingSeconds=0
            recordOnly=false;route=[];routePoint=nil;rideAutomatic=false;watching=keepWatching
        }else if keepWatching {
            storeRide()
            rideId=nil;rideCheck=nil;previous=nil;recognition=RideRecognition();distance=0;movingSeconds=0
            status=featureText("Automatischer Start bereit · wartet auf Fahrt","Automatic start ready · waiting for a ride")
            RideLiveActivity.update(speed:nil,status:status,active:true)
        }else{stopLocal()}
    }
    func disableAutomatic() { watching = false; if rideId == nil && !localAlert { stopLocal() } }
    func stopLocal() {
        if localAlert { SOSStore.active = nil }
        resumable = nil
        storeRide()
        RideLiveActivity.end()
        recordOnly = false; route = []; routePoint = nil
        CountdownAudio.shared.stop(key:"caller")
        timer?.invalidate(); timer = nil; location.stopUpdatingLocation(); location.allowsBackgroundLocationUpdates = false
        recognition = RideRecognition()
        latest = nil; previous = nil; running = false; rideId = nil; incidentId = nil; localAlert = false; alertGeneration += 1; delivery = ""; rideAutomatic = false; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller"); watching = false; pendingMode = nil
        updateMotionSensor()
        updateOfflineRelay()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
    }
}
