import AVFoundation

/// Audio-Session für den Funk. Beim Verlassen wird der Zustand wiederhergestellt, den `RidiverseApp` beim Start setzt
/// (.playback / .moviePlayback), damit Feed-Videos danach wieder normal laufen.
/// Bluetooth-Helme: `.allowBluetooth` schaltet deren Mikrofon frei; ohne Helm oder Kopfhörer kommt der Ton aus dem Lautsprecher.
enum VoiceAudioSession {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
        try session.setActive(true)
    }

    static func restorePlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// false, wenn ein anderer Teil der App (Feed, Story) die Kategorie umgestellt hat und das Mikrofon deshalb stumm wäre.
    static var allowsRecording: Bool { AVAudioSession.sharedInstance().category == .playAndRecord }

    /// true, wenn der Nutzer die Mikrofonfreigabe erteilt hat (fragt bei „noch nicht entschieden“ nach).
    static func requestMicrophone() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted: return true
        case .denied: return false
        default:
            return await withCheckedContinuation { continuation in
                session.requestRecordPermission { continuation.resume(returning: $0) }
            }
        }
    }
}

/// Meldet Unterbrechungen (Telefonanruf, Siri, Wecker) und fremde Umstellungen der Audio-Session.
final class VoiceAudioObserver {
    private var tokens: [NSObjectProtocol] = []

    /// Die Rückrufe laufen auf dem Haupt-Thread. `onInterruption(true)` = begonnen, `false` = beendet.
    init(onInterruption: @escaping (Bool) -> Void, onCategoryChange: @escaping () -> Void) {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            onInterruption(type == .began)
        })
        tokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .categoryChange else { return }
            onCategoryChange()
        })
    }

    deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
}
