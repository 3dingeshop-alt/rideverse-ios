import AVFoundation

/// Schreibt Kamerabilder und Mikrofonton in eine Datei. Nur für die Aufnahme mit Unschärfe. Alles läuft auf der Bilder-Warteschlange
/// der Kamera; Meldungen kommen ebenfalls von dort.
final class CameraWriter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    var onStarted: (() -> Void)?
    /// Rechnet jedes Kamerabild um (Unschärfe), auch ohne laufende Aufnahme für die Vorschau.
    var transform: ((CMSampleBuffer) -> CMSampleBuffer?)?
    /// `nil`, wenn die Aufnahme nicht gespeichert werden konnte.
    var onFinished: ((URL?) -> Void)?

    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput?
    private var audio: AVAssetWriterInput?
    private var began: CMTime?
    private var maxSeconds = 0.0
    private let lock = NSLock()
    private var active = false

    /// Von jeder Warteschlange aus lesbar.
    var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    private func setActive(_ value: Bool) {
        lock.lock(); active = value; lock.unlock()
    }

    func start(_ url: URL, video settings: [String: Any]?, audio audioSettings: [String: Any]?, maxSeconds: Double) {
        guard !isActive, let next = try? AVAssetWriter(outputURL: url, fileType: .mov) else { onFinished?(nil); return }
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: settings ?? [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1080, AVVideoHeightKey: 1920
        ])
        picture.expectsMediaDataInRealTime = true
        guard next.canAdd(picture) else { onFinished?(nil); return }
        next.add(picture)
        var sound: AVAssetWriterInput?
        if let audioSettings {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            if next.canAdd(input) { next.add(input); sound = input }
        }
        guard next.startWriting() else { onFinished?(nil); return }
        writer = next
        video = picture
        audio = sound
        began = nil
        self.maxSeconds = maxSeconds
        setActive(true)
    }

    func stop() {
        guard isActive, let writer else { return }
        setActive(false)
        let hasPicture = began != nil
        video?.markAsFinished()
        audio?.markAsFinished()
        self.writer = nil
        video = nil
        audio = nil
        began = nil
        guard hasPicture, writer.status == .writing else {
            writer.cancelWriting()
            onFinished?(nil)
            return
        }
        writer.finishWriting { [weak self] in self?.onFinished?(writer.status == .completed ? writer.outputURL : nil) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        var sampleBuffer = sampleBuffer
        if output is AVCaptureVideoDataOutput, let transform {
            guard let rendered = autoreleasepool(invoking: { transform(sampleBuffer) }) else { return }
            sampleBuffer = rendered
        }
        guard isActive, let writer else { return }
        guard writer.status == .writing else { stop(); return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if output is AVCaptureVideoDataOutput {
            if began == nil {
                writer.startSession(atSourceTime: time)
                began = time
                onStarted?()
            }
            if let video, video.isReadyForMoreMediaData { video.append(sampleBuffer) }
            if let began, CMTimeSubtract(time, began).seconds >= maxSeconds { stop() }
        } else if let began, CMTimeCompare(time, began) >= 0, let audio, audio.isReadyForMoreMediaData {
            audio.append(sampleBuffer)
        }
    }
}
