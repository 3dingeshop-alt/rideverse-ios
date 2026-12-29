import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Alarm authorization is requested during setup, never during an emergency.
@MainActor enum SystemSafetyAlarm {
    private static var active: UUID?
    static func authorize() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return (try? await AlarmManager.shared.requestAuthorization()) == .authorized }
        #endif
        return false
    }
    /// false vor iOS 26: Dort gibt es keinen Systemalarm, also auch nichts zu erlauben.
    static var isSupported: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return true }
        #endif
        return false
    }
    static var isAuthorized: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .authorized }
        #endif
        return false
    }
    /// Noch nie gefragt: Dann kann iOS den Dialog zeigen; sonst hilft nur noch die Einstellungen-App.
    static var isUndetermined: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .notDetermined }
        #endif
        return false
    }
    static func start(seconds: Double,incoming:Bool=false) {
        stop()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), AlarmManager.shared.authorizationState == .authorized {
            let id = UUID(); active = id
            Task {
                let presentation = AlarmPresentation.Alert(title: "RideVerse SOS", stopButton: AlarmButton(text: LocalizedStringResource(stringLiteral: featureText("Ton aus", "Mute")), textColor: .white, systemImageName: "speaker.slash.fill"))
                let attributes = AlarmAttributes<SafetyAlarmMetadata>(presentation: AlarmPresentation(alert: presentation), tintColor: AppColor.accent)
                let configuration = AlarmManager.AlarmConfiguration<SafetyAlarmMetadata>(schedule: .fixed(Date().addingTimeInterval(1)), attributes: attributes, sound:incoming ? .named(AlarmVoice.incoming + ".caf") : UserDefaults.standard.string(forKey:"sos-system-tone") != "system" ? .named("rideverse-alarm.wav") : .default)
                do {
                    _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
                    guard active == id else { try? AlarmManager.shared.stop(id: id); try? AlarmManager.shared.cancel(id: id); return }
                    try? await Task.sleep(nanoseconds: UInt64(max(1,seconds) * 1_000_000_000))
                    if active == id { stop() }
                } catch { if active == id { active = nil } }
            }
        }
        #endif
    }
    static func stop() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), let id = active { try? AlarmManager.shared.stop(id:id); try? AlarmManager.shared.cancel(id:id) }
        #endif
        active = nil
    }
}
#if canImport(AlarmKit)
@available(iOS 26.0, *) private struct SafetyAlarmMetadata: AlarmMetadata {}
#endif
