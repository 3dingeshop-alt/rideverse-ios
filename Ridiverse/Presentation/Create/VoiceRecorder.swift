import AVFoundation

/// Nimmt die Stimme zum Nachvertonen auf. Ohne Kopfhörer bleibt die Vorschau dabei stumm, sonst nähme das Mikrofon sie mit auf.
@MainActor final class VoiceRecorder {
    enum Failure: Error { case denied, failed }
    private var recorder: AVAudioRecorder?

    var isRecording: Bool { recorder != nil }

    static var headphonesConnected: Bool {
        let ports: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }

    /// Bereitet alles vor; `begin` startet dann ohne Verzögerung zusammen mit dem Video.
    func prepare() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Failure.denied }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let next = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1
            ])
            next.prepareToRecord()
            recorder = next
        } catch {
            restoreSession()
            throw Failure.failed
        }
    }

    func begin() -> Bool { recorder?.record() ?? false }

    /// Datei und Länge der Aufnahme.
    func stop() -> (url: URL, duration: Double)? {
        guard let active = recorder else { return nil }
        let length = active.currentTime
        active.stop()
        recorder = nil
        restoreSession()
        return length > 0.2 ? (active.url, length) : nil
    }

    private func restoreSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }
}
