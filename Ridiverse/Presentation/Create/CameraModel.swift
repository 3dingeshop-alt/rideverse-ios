import SwiftUI
import AVFoundation
import UIKit

/// Kamera für den Erstellen-Ablauf (nur AVFoundation, keine neue Bibliothek). Kamera und Mikrofon werden erst gefragt,
/// wenn jemand auf „+“ tippt. Sitzungsarbeit läuft auf einer eigenen Warteschlange, Zustände werden auf dem Hauptthread gesetzt.
final class CameraModel: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate, AVCapturePhotoCaptureDelegate {
    @Published var denied = false
    @Published var isRecording = false
    @Published var torchOn = false
    @Published var elapsed: Double = 0
    @Published var zoom: CGFloat = 1

    let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "rideverse.camera")
    private var position: AVCaptureDevice.Position = .back
    private var videoInput: AVCaptureDeviceInput?
    /// Nur vorhanden, solange ohne Sound aufgenommen wird. Wird ausschließlich auf `queue` benutzt.
    private var audioInput: AVCaptureDeviceInput?
    private var microphoneAllowed = false
    private var configured = false
    private var timer: Timer?

    var onVideo: ((URL) -> Void)?
    var onPhoto: ((Data) -> Void)?
    /// Die Aufnahme läuft wirklich; erst jetzt startet die Musik, damit sie später zum Bild passt.
    var onRecordingStarted: (() -> Void)?

    /// Kopfhörer sind verbunden: Nur dann ist die Musik beim Aufnehmen zu hören.
    @Published private(set) var headphones = false
    /// Musik der laufenden Aufnahme. Sie läuft immer mit, über den Lautsprecher aber mit Lautstärke 0.
    private var music: AVAudioPlayer?
    private var routeObserver: NSObjectProtocol?

    override init() {
        super.init()
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateRoute()
        }
    }

    deinit { if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) } }

    static var headphonesConnected: Bool {
        let ports: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }

    /// Nur auf dem Hauptthread. Werden Kopfhörer während der Aufnahme abgesteckt, verstummt die Musik.
    private func updateRoute() {
        let connected = Self.headphonesConnected
        music?.volume = connected ? 1 : 0
        if headphones != connected { headphones = connected }
    }

    func prepareMusic(_ url: URL?) {
        music?.stop()
        music = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        music?.numberOfLoops = -1
        updateRoute()
        music?.prepareToPlay()
    }

    func playMusic() {
        updateRoute()
        music?.play()
    }

    func stopMusic() { music?.stop() }

    /// Tonweg passend zur Aufnahme. Mit Sound nimmt das Mikrofon wie bei TikTok gar nicht auf (keine Tonspur im Video;
    /// nachvertonen kann man in der Bearbeitung) und der Lautsprecher bleibt stumm. Ohne Sound wird mit Mikrofon aufgenommen.
    /// Schlägt ein Schritt fehl, wird trotzdem aufgenommen.
    func configureAudio(withSound: Bool) {
        let audio = AVAudioSession.sharedInstance()
        if withSound {
            try? audio.setCategory(.playback, mode: .default)
        } else {
            try? audio.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .mixWithOthers, .allowBluetooth])
        }
        try? audio.setActive(true)
        DispatchQueue.main.async { self.updateRoute() }
        queue.async { self.setMicrophone(!withSound) }
    }

    /// Nur auf `queue`. Ohne Mikrofon-Eingang schreibt iOS keine Tonspur; während einer Aufnahme bleibt alles, wie es ist.
    private func setMicrophone(_ wanted: Bool) {
        guard configured, !movieOutput.isRecording else { return }
        if wanted {
            guard microphoneAllowed, audioInput == nil else { return }
            session.beginConfiguration()
            addAudioInput()
            session.commitConfiguration()
        } else if let current = audioInput {
            session.beginConfiguration()
            session.removeInput(current)
            session.commitConfiguration()
            audioInput = nil
        }
    }

    private func addAudioInput() {
        guard let microphone = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: microphone),
              session.canAddInput(input) else { return }
        session.addInput(input)
        audioInput = input
    }

    func start() async {
        let video = await AVCaptureDevice.requestAccess(for: .video)
        let audio = await AVCaptureDevice.requestAccess(for: .audio)
        guard video else { await MainActor.run { self.denied = true }; return }
        configureAudio(withSound: false)
        queue.async {
            if !self.configured { self.configure(withAudio: audio) }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    private func configure(withAudio: Bool) {
        session.beginConfiguration()
        session.automaticallyConfiguresApplicationAudioSession = false
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        addVideoInput()
        microphoneAllowed = withAudio
        if withAudio { addAudioInput() }
        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        orientOutputs()
        session.commitConfiguration()
        configured = true
    }

    private func addVideoInput() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        if let old = videoInput { session.removeInput(old) }
        if session.canAddInput(input) { session.addInput(input); videoInput = input }
    }

    /// Immer Hochformat; die Frontkamera wird wie in der Vorschau gespiegelt.
    private func orientOutputs() {
        for output in [movieOutput as AVCaptureOutput, photoOutput as AVCaptureOutput] {
            guard let connection = output.connection(with: .video) else { continue }
            if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
        }
    }

    func stop() {
        timer?.invalidate()
        queue.async {
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        }
    }

    func flip() {
        guard !isRecording else { return }
        torchOn = false
        zoom = 1
        queue.async {
            self.position = self.position == .back ? .front : .back
            self.session.beginConfiguration()
            self.addVideoInput()
            self.orientOutputs()
            self.session.commitConfiguration()
            self.applyZoom(1)
        }
    }

    /// Digitaler Zoom, auch während der Aufnahme.
    func setZoom(_ factor: CGFloat) {
        let wanted = min(6, max(1, factor))
        zoom = wanted
        queue.async { self.applyZoom(wanted) }
    }

    private func applyZoom(_ factor: CGFloat) {
        guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = max(1, min(factor, device.activeFormat.videoMaxZoomFactor))
        device.unlockForConfiguration()
    }

    func toggleTorch() {
        guard let device = videoInput?.device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        let next = !torchOn
        device.torchMode = next ? .on : .off
        device.unlockForConfiguration()
        torchOn = next
    }

    func startRecording(maxSeconds: Int) {
        guard !movieOutput.isRecording, session.isRunning else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("camera-\(UUID().uuidString).mov")
        movieOutput.maxRecordedDuration = CMTime(seconds: Double(maxSeconds), preferredTimescale: 600)
        isRecording = true
        elapsed = 0
        let began = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.elapsed = min(Double(maxSeconds), Date().timeIntervalSince(began))
        }
        queue.async { self.movieOutput.startRecording(to: url, recordingDelegate: self) }
    }

    func stopRecording() {
        queue.async { if self.movieOutput.isRecording { self.movieOutput.stopRecording() } }
    }

    func takePhoto() {
        guard session.isRunning else { return }
        queue.async { self.photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: self) }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async { self.onRecordingStarted?() }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        // Beim Erreichen der Höchstdauer meldet iOS einen „Fehler“, die Datei ist trotzdem vollständig.
        let finished = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        DispatchQueue.main.async {
            self.timer?.invalidate()
            self.isRecording = false
            if finished { self.onVideo?(outputFileURL) }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else { return }
        DispatchQueue.main.async {
            if let image = UIImage(data: data), let jpeg = OverlayRenderer.jpeg(image) { self.onPhoto?(jpeg) }
        }
    }
}

/// Live-Bild der Kamera (füllt die Fläche).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
