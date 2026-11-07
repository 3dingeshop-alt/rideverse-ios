import Foundation
import CoreLocation
import CoreMotion
import FirebaseAuth
import UserNotifications
import AudioToolbox

@MainActor final class SafetyNotificationRouter: ObservableObject {
    static let shared = SafetyNotificationRouter()
    @Published var request = 0
    func open() { request += 1 }
}

@MainActor final class RideSafetyMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = RideSafetyMonitor()
    enum Mode: Equatable { case ride, automatic, alert }
    @Published var status = ""
    @Published var hasAlert = false
    /// Ende des Countdowns (Wandzeit) für das Vollbild mit großer Abbrechen-Schaltfläche; nil = kein Countdown.
    @Published var countdownEndsAt: Date?
    /// true, wenn der laufende Countdown von der Sturzerkennung ausgelöst wurde.
    @Published var countdownIsFall = false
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
    private var rideId: String?
    private var incidentId: String?
    private var watching = false
    private var automaticAllowed = false
    private var fallDetectionEnabled = false
    var motionAvailable: Bool { motion.isDeviceMotionAvailable || motion.isAccelerometerAvailable }
    func setFallDetection(_ enabled: Bool) { fallDetectionEnabled = enabled; if !enabled { recognition = RideRecognition() } }
    private var learnedAverage = 0.0
    private var learnedKey = ""
    private var serverOffset = 0.0
    private var alertEnd = 0.0
    private var dispatchAt = 0.0
    private var uploading = false
    private var requesting = false
    private var lastUpload = 0.0
    private var timer: Timer?
    private var running = false
    private var tickTask: Task<Void, Never>?
    override init() {
        super.init(); location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.distanceFilter = kCLDistanceFilterNone
        location.pausesLocationUpdatesAutomatically = false
        location.activityType = .otherNavigation
        location.showsBackgroundLocationIndicator = true
    }
    private var signedIn: Bool { ownerUid != nil && Auth.auth().currentUser?.uid == ownerUid }
    func begin(mode: Mode) async {
        guard !requesting else { return }; requesting = true; defer { requesting = false }
        ownerUid = Auth.auth().currentUser?.uid
        guard signedIn else { return }
        do {
            let state = try await api.call("getSafetyStatus")
            serverOffset = state.featureNumber("serverNow") / 1000 - Date().timeIntervalSince1970
            guard state.featureBool("enabled"), state.featureBool("profileReady") else { status = featureText("Notfallpass noch nicht freigeschaltet.", "Safety pass is not enabled yet."); return }
            automaticAllowed = state.featureBool("autoDetectionEnabled")
            fallDetectionEnabled = state.featureBool("fallDetectionEnabled")
            learnedKey = state.featureString("learningKey")
            learnedAverage = state.featureRecord("learning").featureNumber("averageSpeedMps")
            if mode == .automatic {
                guard state.featureBool("autoOptIn"), automaticAllowed, state.featureRecord("learning").featureNumber("count") >= 3 else { status = featureText("Es fehlen Lernfahrten oder die gesonderte Freischaltung.", "Learning rides or separate enablement are missing."); return }
            }
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if location.authorizationStatus == .notDetermined {
                pendingMode = mode; location.requestWhenInUseAuthorization(); return
            }
            if mode != .alert && location.authorizationStatus != .authorizedAlways && location.authorizationStatus != .authorizedWhenInUse {
                status = featureText("Für die Fahrt wird die Standortberechtigung benötigt.", "Location permission is required for a ride."); return
            }
            if mode == .automatic && location.authorizationStatus != .authorizedAlways {
                pendingMode = mode; location.requestAlwaysAuthorization(); status = featureText("Automatische Fahrterkennung benötigt die bewusst erteilte Hintergrundfreigabe.", "Automatic ride detection requires explicit background permission."); return
            }
            if mode == .ride && rideId == nil {
                let response = try await api.call("startSafetyRide", ["automatic": false]); rideId = response.featureString("rideId"); recognition = RideRecognition(); distance = 0; movingSeconds = 0; previous = nil
            }
            if mode == .automatic { watching = true }
            if location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse {
                location.allowsBackgroundLocationUpdates = true; location.startUpdatingLocation()
            }
            if motion.isDeviceMotionAvailable {
                motion.deviceMotionUpdateInterval = 0.02
                motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
                    guard let sample else { return }
                    let x = sample.userAcceleration.x + sample.gravity.x, y = sample.userAcceleration.y + sample.gravity.y, z = sample.userAcceleration.z + sample.gravity.z
                    Task { @MainActor in self?.recognition.motion(at: sample.timestamp, g: sqrt(x*x + y*y + z*z)) }
                }
            } else if motion.isAccelerometerAvailable {
                motion.accelerometerUpdateInterval = 0.02
                motion.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
                    guard let sample else { return }
                    let a = sample.acceleration
                    Task { @MainActor in self?.recognition.motion(at: sample.timestamp, g: sqrt(a.x*a.x + a.y*a.y + a.z*a.z)) }
                }
            }
            running = true
            if mode == .alert { await trigger() }
            else { status = featureText("Fahrt aktiv – Standort bleibt auf dem Gerät.", "Ride active – location stays on this device.") }
            startTimer()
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
        if rideId != nil {
            if let previous { let seconds = value.timestamp.timeIntervalSince(previous.timestamp), meters = value.distance(from: previous)
                if seconds >= 1, seconds <= 30, meters / seconds >= 1, meters / seconds <= 55, value.horizontalAccuracy <= 30, previous.horizontalAccuracy <= 30 { distance += meters; movingSeconds += seconds }
            }
            previous = value
        }
        let capturedAt = ProcessInfo.processInfo.systemUptime + value.timestamp.timeIntervalSinceNow
        let auto = recognition.fix(at: capturedAt, speed: value.speed, accuracy: value.horizontalAccuracy, learnedAverage: learnedAverage)
        if watching && automaticAllowed && rideId == nil && auto && !requesting {
            requesting = true
            Task { defer { requesting = false }; do { let response = try await api.call("startSafetyRide", ["automatic": true,"learningKey":learnedKey]); rideId = response.featureString("rideId"); recognition = RideRecognition(); distance = 0; movingSeconds = 0; previous = nil } catch { status = featureText(error.localizedDescription, "Automatic ride start failed.");watching=false;if rideId == nil && incidentId == nil { stopLocal() } } }
        }
        if timer == nil { startTimer() }
    }
    private func coordinate() -> [String: Any]? {
        guard let latest, abs(latest.timestamp.timeIntervalSinceNow) <= 120, latest.horizontalAccuracy <= 200 else { return nil }
        return ["latitude":latest.coordinate.latitude,"longitude":latest.coordinate.longitude,"accuracy":latest.horizontalAccuracy,"capturedAt":(latest.timestamp.timeIntervalSince1970 + serverOffset)*1000]
    }
    private func trigger(automatic: Bool = false) async {
        guard incidentId == nil, signedIn else { return }
        do {
            var data: [String: Any] = ["automatic":automatic]; if let coordinate = coordinate() { data["location"] = coordinate }
            let response = try await api.call("triggerSafetyAlert", data)
            incidentId = response.featureString("incidentId"); hasAlert = true
            let now = ProcessInfo.processInfo.systemUptime
            let serverNow = response.featureNumber("serverNow") > 0 ? response.featureNumber("serverNow") : (Date().timeIntervalSince1970 + serverOffset) * 1000
            dispatchAt = now + max(0,(response.featureNumber("dispatchAt") - serverNow)/1000)
            alertEnd = now + max(0,(response.featureNumber("endsAt") - serverNow)/1000)
            CountdownAudio.shared.start(key:"caller", seconds:max(0,dispatchAt-now))
            countdownEndsAt = Date().addingTimeInterval(max(0,dispatchAt-now)); countdownIsFall = automatic
            AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
            let content = UNMutableNotificationContent(); content.title = "RideVerse SOS"; content.body = featureText("Möglicher Notfall: Du hast 60 Sekunden zum Abbrechen. Öffne RideVerse und tippe auf „Mir geht’s gut“.", "Possible incident: you have 60 seconds to cancel. Open RideVerse and tap I am safe."); content.sound = .default
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"rideverse-safety-alert",content:content,trigger:nil))
        } catch { status = featureText("Alarm NICHT beauftragt. Verbindung prüfen; bei akuter Gefahr 112.", "Alert NOT submitted. Check connectivity; contact emergency services if needed.") }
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
        if let id = incidentId {
            if now >= alertEnd {
                _ = try? await api.call("stopSafetyAlert", ["incidentId":id]); incidentId = nil; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller"); latest = nil
                status = featureText("Standortfreigabe abgelaufen.", "Location sharing expired.")
                if rideId == nil && !watching { stopLocal() }; return
            }
            let remaining = Int(max(0,dispatchAt-now))
            status = remaining > 0 ? "SOS: \(remaining) s · " + featureText("Mir geht’s gut zum Abbrechen", "Tap I am safe to cancel") : featureText("Standortfreigabe aktiv – Versandstatus in der App prüfen.", "Location sharing active – check email submission status in the app.")
            if remaining <= 0 { CountdownAudio.shared.stop(key:"caller"); countdownEndsAt = nil }
            if remaining > 0 && remaining % 10 == 0 { AudioServicesPlayAlertSound(kSystemSoundID_Vibrate) }
            if now - lastUpload >= 15, !uploading, let coordinate = coordinate() {
                uploading = true; defer { uploading = false }; lastUpload = now
                if let response = try? await api.call("updateSafetyLocation", ["incidentId":id,"location":coordinate]), !response.featureBool("active") { incidentId = nil; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller") }
            }
        } else if rideId != nil && fallDetectionEnabled && motionAvailable && recognition.possibleFall(at:now) { await trigger(automatic:true) }
    }
    func cancelAlert() async {
        guard let id = incidentId else { return }
        do {
            _ = try await api.call("stopSafetyAlert", ["incidentId":id]); incidentId = nil; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller")
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
            status = featureText("Sicherheitsmeldung beendet.", "Safety alert ended.")
            if rideId == nil && !watching { stopLocal() }
        } catch { status = featureText("Serverfreigabe konnte nicht beendet werden. Verbindung prüfen und erneut versuchen.", "Could not stop sharing on the server. Check connectivity and retry.") }
    }
    func finish() async {
        if incidentId != nil { await cancelAlert(); if incidentId != nil { return } }
        if rideId != nil { _ = try? await api.call("finishSafetyRide", ["summary":["movingSeconds":movingSeconds,"distanceMeters":distance,"averageSpeedMps":movingSeconds > 0 ? distance/movingSeconds : 0]]) }
        stopLocal()
    }
    func disableAutomatic() { watching = false; if rideId == nil && incidentId == nil { stopLocal() } }
    func stopLocal() {
        CountdownAudio.shared.stop(key:"caller")
        timer?.invalidate(); timer = nil; motion.stopDeviceMotionUpdates(); motion.stopAccelerometerUpdates(); location.stopUpdatingLocation(); location.allowsBackgroundLocationUpdates = false
        recognition = RideRecognition()
        latest = nil; previous = nil; running = false; rideId = nil; incidentId = nil; hasAlert = false; countdownEndsAt = nil; CountdownAudio.shared.stop(key:"caller"); watching = false; pendingMode = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["rideverse-safety-alert"])
    }
}
