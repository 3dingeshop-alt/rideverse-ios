import AVFoundation
import UIKit

/// Kamera für den Erstellen-Ablauf (nur AVFoundation). Zwei Betriebsarten:
/// Normal nimmt mit `AVCaptureMovieFileOutput` in Full HD auf, mit allen Linsen und Stabilisierung.
/// „Unschärfe“ nutzt Apples Kinomodus (ab iOS 26 auf passenden iPhones): Das angetippte Objekt bleibt scharf, der Hintergrund
/// wird weich. Dabei schreibt `CameraWriter` die fertig gerechneten Bilder, weil die normale Datei nur Tiefendaten enthielte.
/// Sitzungsarbeit läuft auf `queue`, Zustände werden auf dem Hauptthread gesetzt.
final class CameraEngine: NSObject, ObservableObject {
    enum Failure {
        /// Die Kamera lief nicht und ließ sich nicht neu starten.
        case stopped
        case storageFull
        /// Fehlernummer von iOS, soweit bekannt.
        case other(Int?)
    }

    @Published private(set) var denied = false
    @Published private(set) var isRecording = false
    @Published private(set) var torchOn = false
    @Published private(set) var hasTorch = false
    @Published private(set) var elapsed = 0.0
    /// Zoom, wie er angezeigt wird (1 = normale Linse).
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var lenses: [CGFloat] = [1]
    @Published private(set) var isFront = false
    enum BlurState: Equatable {
        /// Die Kamera startet noch; bis dahin steht nichts fest.
        case starting
        case ready
        /// iOS ist älter als 26.
        case needsUpdate
        /// iOS nennt für keine Kamera dieses iPhones ein passendes Format.
        case unsupported
        /// Nur die Kamera auf der anderen Seite kann es.
        case otherSide
        /// Eigentlich vorhanden, ließ sich aber nicht einschalten.
        case failed
    }
    /// Ob sich der Hintergrund live unscharf rechnen lässt, und wenn nicht, warum.
    @Published private(set) var blurState: BlurState = .starting
    /// Was iOS über die Kameras meldet (zum Weitergeben, wenn etwas nicht geht).
    @Published private(set) var blurInfo = ""
    @Published private(set) var blurOn = false
    @Published private(set) var switching = false
    /// Helligkeit in Blendenstufen.
    @Published private(set) var exposure: Float = 0

    let session = AVCaptureSession()
    var onClip: ((URL) -> Void)?
    var onPhoto: ((Data) -> Void)?
    var onFailure: ((Failure) -> Void)?
    /// Die Aufnahme läuft wirklich; erst jetzt startet die Musik, damit sie zum Bild passt.
    var onRecordingStarted: (() -> Void)?

    private let queue = DispatchQueue(label: "rideverse.camera")
    private let sampleQueue = DispatchQueue(label: "rideverse.camera.samples", qos: .userInitiated)
    private let movieOutput = AVCaptureMovieFileOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let writer = CameraWriter()
    /// Von iOS erkannte Motive. Ohne diesen Ausgang kann der Kinomodus nichts verfolgen.
    private let subjectOutput = AVCaptureMetadataOutput()
    let subjects = SubjectTracker()

    // Nur auf `queue`.
    private var position: AVCaptureDevice.Position = .back
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var microphoneAllowed = false
    private var microphoneWanted = true
    private var configured = false
    private var shouldRun = false
    /// Zeitpunkte der letzten Abbrüche durch iOS, um eine Endlosschleife beim Neustart zu vermeiden.
    private var crashes: [Date] = []
    private var blurActive = false
    /// Kameraseiten, auf denen der letzte Versuch gescheitert ist.
    private var blurFailures: Set<Int> = []
    /// Zoomwert der Kamera, der der normalen Linse entspricht (2 bei Kameras mit Ultraweitwinkel).
    private var wideFactor: CGFloat = 1

    private var timer: Timer?
    private var music: AVAudioPlayer?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        writer.onStarted = { [weak self] in self?.started() }
        writer.onFinished = { [weak self] url in self?.finished(url, failure: .other(nil)) }
        observeSession()
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    // MARK: Abbrüche durch iOS

    /// Ohne Neustart bliebe nach einem Abbruch (z. B. weil der Ton gerade umgestellt wird) das letzte Bild stehen.
    private func observeSession() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: Notification.Name("AVCaptureSessionRuntimeErrorNotification"), object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.restartAfterError() }
            },
            center.addObserver(forName: Notification.Name("AVCaptureSessionInterruptionEndedNotification"), object: session, queue: nil) { [weak self] _ in
                self?.resume()
            }
        ]
    }

    private func restartAfterError() {
        guard shouldRun, configured else { return }
        crashes = crashes.filter { $0.timeIntervalSinceNow > -10 } + [Date()]
        guard crashes.count <= 5 else { return }
        if crashes.count >= 3 {
            // Mehrfach hintereinander: lieber ein Bild ohne Ton als gar kein Bild.
            microphoneWanted = false
            session.beginConfiguration()
            applyMicrophone()
            session.commitConfiguration()
        }
        activateAudio()
        if !session.isRunning { session.startRunning() }
    }

    /// Startet die Kamera wieder, falls iOS sie angehalten hat.
    func resume() {
        queue.async { [self] in
            guard shouldRun, configured, !session.isRunning else { return }
            activateAudio()
            session.startRunning()
        }
    }

    // MARK: Musik und Ton

    /// Bei mehreren Abschnitten läuft der Sound dort weiter, wo der letzte Abschnitt aufgehört hat.
    func prepareMusic(_ url: URL?, at offset: Double) {
        music?.stop()
        music = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        guard let music else { return }
        music.numberOfLoops = -1
        if music.duration > 0 { music.currentTime = offset.truncatingRemainder(dividingBy: music.duration) }
        music.prepareToPlay()
    }

    func playMusic() { music?.play() }
    func stopMusic() { music?.stop() }

    /// Mit Sound nimmt das Mikrofon nicht auf und die Musik läuft laut mit. Ohne Sound wird mit Mikrofon aufgenommen.
    func configureAudio(withSound: Bool) {
        queue.async { [self] in
            microphoneWanted = !withSound
            guard configured, !recordingNow else { return }
            // Reihenfolge wichtig: Ein angeschlossenes Mikrofon ohne Aufnahme-Ton lässt iOS die Kamera anhalten.
            if microphoneWanted { activateAudio() }
            session.beginConfiguration()
            applyMicrophone()
            session.commitConfiguration()
            if !microphoneWanted { activateAudio() }
            if shouldRun, !session.isRunning { session.startRunning() }
        }
    }

    /// Nimmt das Mikrofon heraus, bevor ein anderer Bildschirm den Ton auf Wiedergabe stellt (Sound-Auswahl).
    func releaseMicrophone() {
        queue.async { [self] in
            guard configured, !recordingNow, audioInput != nil else { return }
            microphoneWanted = false
            session.beginConfiguration()
            applyMicrophone()
            session.commitConfiguration()
        }
    }

    private func activateAudio() {
        let audio = AVAudioSession.sharedInstance()
        if microphoneWanted, microphoneAllowed {
            try? audio.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothA2DP])
        } else {
            try? audio.setCategory(.playback, mode: .default)
        }
        try? audio.setActive(true)
    }

    /// Ohne Mikrofon-Eingang schreibt iOS keine Tonspur.
    private func applyMicrophone() {
        if microphoneWanted, microphoneAllowed, audioInput == nil {
            guard let device = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
            session.addInput(input)
            audioInput = input
        } else if !microphoneWanted, let current = audioInput {
            session.removeInput(current)
            audioInput = nil
        }
    }

    private var recordingNow: Bool { movieOutput.isRecording || writer.isActive }

    // MARK: Start und Stopp

    func start(withSound: Bool) async {
        let video = await AVCaptureDevice.requestAccess(for: .video)
        let audio = await AVCaptureDevice.requestAccess(for: .audio)
        guard video else { await MainActor.run { self.denied = true }; return }
        queue.async { [self] in
            microphoneAllowed = audio
            microphoneWanted = !withSound
            shouldRun = true
            // Erst der Ton, dann Mikrofon und Kamera; umgekehrt bricht iOS die Kamera sofort wieder ab.
            activateAudio()
            if !configured { configure() }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        timer?.invalidate()
        stopMusic()
        queue.async { [self] in
            shouldRun = false
            if movieOutput.isRecording { movieOutput.stopRecording() }
            sampleQueue.async { self.writer.stop() }
            if session.isRunning { session.stopRunning() }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        }
    }

    private func configure() {
        videoOutput.setSampleBufferDelegate(writer, queue: sampleQueue)
        audioOutput.setSampleBufferDelegate(writer, queue: sampleQueue)
        session.automaticallyConfiguresApplicationAudioSession = false
        rebuild(blur: false)
        configured = true
    }

    /// Baut Eingang und Ausgänge für Kamera und Betriebsart neu auf.
    private func rebuild(blur: Bool) {
        session.beginConfiguration()
        if #available(iOS 26.0, *), let old = videoInput, old.isCinematicVideoCaptureEnabled { old.isCinematicVideoCaptureEnabled = false }
        for output in [movieOutput, videoOutput, audioOutput, photoOutput, subjectOutput] as [AVCaptureOutput] where session.outputs.contains(output) { session.removeOutput(output) }
        if let old = videoInput { session.removeInput(old); videoInput = nil }

        blurActive = blur && enableBlur()
        if blur { if blurActive { blurFailures.remove(position.rawValue) } else { blurFailures.insert(position.rawValue) } }
        if !blurActive, let device = CameraDevices.best(position), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
        }
        applyMicrophone()
        if !blurActive {
            for preset in [AVCaptureSession.Preset.hd1920x1080, .hd1280x720, .high] where session.canSetSessionPreset(preset) {
                session.sessionPreset = preset
                break
            }
        }
        if blurActive {
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
            if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
            addSubjectOutput()
        } else if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        orientOutputs()
        session.commitConfiguration()
        prepareDevice()
        publishState()
    }

    /// iOS verlangt im Kinomodus genau die von ihm genannten Motivarten.
    private func addSubjectOutput() {
        DispatchQueue.main.async { self.subjects.clear() }
        guard #available(iOS 26.0, *), session.canAddOutput(subjectOutput) else { return }
        session.addOutput(subjectOutput)
        let needed = subjectOutput.requiredMetadataObjectTypesForCinematicVideoCapture
        guard !needed.isEmpty, Set(needed).isSubset(of: Set(subjectOutput.availableMetadataObjectTypes)) else { session.removeOutput(subjectOutput); return }
        subjectOutput.metadataObjectTypes = needed
        subjectOutput.setMetadataObjectsDelegate(subjects, queue: .main)
    }

    /// Schaltet Apples Kinomodus ein. Welche Kamera ihn trägt, ist je nach iPhone verschieden: Der Reihe nach wird jede
    /// Kamera dieser Seite mit jedem passenden Format probiert. Liefert `false`, wenn keine Kombination geht.
    private func enableBlur() -> Bool {
        guard #available(iOS 26.0, *) else { return false }
        for device in CameraDevices.blurCandidates(position) {
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { continue }
            session.addInput(input)
            if session.canSetSessionPreset(.inputPriority) { session.sessionPreset = .inputPriority }
            for format in CameraDevices.blurFormats(device) {
                guard (try? device.lockForConfiguration()) != nil else { break }
                device.activeFormat = format
                device.unlockForConfiguration()
                guard input.isCinematicVideoCaptureSupported else { continue }
                input.isCinematicVideoCaptureEnabled = true
                // Etwas offener als die Voreinstellung, damit der Hintergrund deutlich weich wird.
                input.simulatedAperture = max(format.minSimulatedAperture, format.defaultSimulatedAperture * 0.6)
                videoInput = input
                return true
            }
            session.removeInput(input)
        }
        return false
    }

    private func currentBlurState() -> BlurState {
        guard #available(iOS 26.0, *) else { return .needsUpdate }
        if !CameraDevices.blurCandidates(position).isEmpty { return blurFailures.contains(position.rawValue) ? .failed : .ready }
        return CameraDevices.blurCandidates(position == .back ? .front : .back).isEmpty ? .unsupported : .otherSide
    }

    private func orientOutputs() {
        for output in [movieOutput, videoOutput, photoOutput] as [AVCaptureOutput] {
            guard let connection = output.connection(with: .video) else { continue }
            if connection.isVideoOrientationSupported { connection.videoOrientation = .portrait }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
            if output !== photoOutput, connection.isVideoStabilizationSupported, let format = videoInput?.device.activeFormat {
                let modes: [AVCaptureVideoStabilizationMode] = [.cinematic, .standard]
                connection.preferredVideoStabilizationMode = modes.first { format.isVideoStabilizationModeSupported($0) } ?? .auto
            }
        }
    }

    private func prepareDevice() {
        guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
        wideFactor = CameraDevices.wideFactor(device)
        device.videoZoomFactor = min(max(wideFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        // Im Kinomodus steuert iOS die Schärfe; dort darf die App die Betriebsart nicht setzen.
        if !blurActive, device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isLowLightBoostSupported { device.automaticallyEnablesLowLightBoostWhenAvailable = true }
        device.unlockForConfiguration()
    }

    private func publishState() {
        let device = videoInput?.device
        let lenses = device.map { CameraDevices.lenses($0, wideFactor: wideFactor) } ?? [1]
        let state = currentBlurState()
        let info = CameraDevices.blurReport()
        let torch = device?.hasTorch ?? false
        let front = position == .front
        let blur = blurActive
        DispatchQueue.main.async { [self] in
            self.lenses = lenses
            blurState = state
            blurInfo = info
            blurOn = blur
            hasTorch = torch
            isFront = front
            zoom = 1
            exposure = 0
            torchOn = false
            switching = false
        }
    }

    // MARK: Bedienung

    func flip() {
        guard !isRecording, !switching else { return }
        switching = true
        queue.async { [self] in
            position = position == .back ? .front : .back
            rebuild(blur: blurActive && currentBlurState() == .ready)
        }
    }

    func setBlur(_ on: Bool) {
        guard !isRecording, !switching, on != blurOn else { return }
        switching = true
        queue.async { [self] in rebuild(blur: on) }
    }

    /// Stellt auf die angetippte Stelle scharf. Mit Unschärfe verfolgt die Kamera das Objekt dort und hält es scharf.
    /// `device` ist für den normalen Fokus, `metadata` für den Kinomodus (beide liefert die Vorschau).
    /// Ein zweiter Tipp auf das verfolgte Motiv gibt es wieder frei.
    func focus(device point: CGPoint, metadata: CGPoint) {
        let subject = subjects.subject(at: metadata)
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if #available(iOS 26.0, *), blurActive {
                if let subject {
                    device.setCinematicVideoTrackingFocus(detectedObjectID: subject.id, focusMode: subject.locked ? .weak : .strong)
                } else {
                    device.setCinematicVideoTrackingFocus(at: metadata, focusMode: .strong)
                }
            } else if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            }
            device.setExposureTargetBias(0)
            DispatchQueue.main.async { self.exposure = 0 }
        }
    }

    func setExposure(_ value: Float) {
        let wanted = min(2, max(-2, value))
        exposure = wanted
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            device.setExposureTargetBias(min(device.maxExposureTargetBias, max(device.minExposureTargetBias, wanted)))
            device.unlockForConfiguration()
        }
    }

    /// Angezeigter Zoom; wechselt bei Bedarf selbst die Linse. `smooth` für die Linsenknöpfe.
    func setZoom(_ factor: CGFloat, smooth: Bool = false) {
        let wanted = min(10, max(lenses.first ?? 1, factor))
        zoom = wanted
        queue.async { [self] in
            guard let device = videoInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            let target = min(device.maxAvailableVideoZoomFactor, max(device.minAvailableVideoZoomFactor, wanted * wideFactor))
            if smooth { device.ramp(toVideoZoomFactor: target, withRate: 8) } else {
                if device.isRampingVideoZoom { device.cancelVideoZoomRamp() }
                device.videoZoomFactor = target
            }
            device.unlockForConfiguration()
        }
    }

    func toggleTorch() {
        let next = !torchOn
        queue.async { [self] in
            guard let device = videoInput?.device, device.hasTorch, device.isTorchAvailable, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = next ? .on : .off
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.torchOn = next }
        }
    }

    // MARK: Aufnahme

    func startRecording(maxSeconds: Double) {
        guard !isRecording, !switching, maxSeconds > 0.2 else { return }
        isRecording = true
        elapsed = 0
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("camera-\(UUID().uuidString).mov")
        queue.async { [self] in
            if !session.isRunning { activateAudio(); session.startRunning() }
            guard session.isRunning else { finished(nil, failure: .stopped); return }
            if blurActive {
                let settings = videoOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov)
                let sound = audioInput == nil ? nil : audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov)
                sampleQueue.async { self.writer.start(url, video: settings, audio: sound, maxSeconds: maxSeconds) }
            } else {
                guard movieOutput.connection(with: .video) != nil else { finished(nil, failure: .stopped); return }
                movieOutput.maxRecordedDuration = CMTime(seconds: maxSeconds, preferredTimescale: 600)
                movieOutput.startRecording(to: url, recordingDelegate: self)
            }
        }
    }

    func stopRecording() {
        queue.async { [self] in
            if movieOutput.isRecording { movieOutput.stopRecording() }
            sampleQueue.async { self.writer.stop() }
        }
    }

    func takePhoto() {
        guard !switching else { return }
        queue.async { [self] in
            if !session.isRunning { session.startRunning() }
            guard session.isRunning, photoOutput.connection(with: .video) != nil else { finished(nil, failure: .stopped); return }
            photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    private func started() {
        DispatchQueue.main.async { [self] in
            guard isRecording else { return }
            let began = Date()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.elapsed = Date().timeIntervalSince(began) }
            onRecordingStarted?()
        }
    }

    private func finished(_ url: URL?, failure: Failure) {
        DispatchQueue.main.async { [self] in
            timer?.invalidate()
            stopMusic()
            isRecording = false
            elapsed = 0
            if let url { onClip?(url) } else { onFailure?(failure) }
        }
    }
}

extension CameraEngine: AVCaptureFileOutputRecordingDelegate, AVCapturePhotoCaptureDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) { started() }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        // Beim Erreichen der Höchstdauer meldet iOS einen „Fehler“, die Datei ist trotzdem vollständig.
        let complete = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
        let code = (error as NSError?)?.code
        finished(complete ? outputFileURL : nil, failure: code == AVError.Code.diskFull.rawValue ? .storageFull : .other(code))
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let jpeg = error == nil ? photo.fileDataRepresentation().flatMap { UIImage(data: $0) }.flatMap { OverlayRenderer.jpeg($0) } : nil
        DispatchQueue.main.async { if let jpeg { self.onPhoto?(jpeg) } else { self.onFailure?(.other((error as NSError?)?.code)) } }
    }
}

/// Auswahl der Kameras und Linsen.
enum CameraDevices {
    /// Kamera mit den meisten Linsen; iOS wechselt beim Zoomen selbst.
    static func best(_ position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = position == .front
            ? [.builtInWideAngleCamera]
            : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        for type in types {
            if let device = AVCaptureDevice.default(type, for: .video, position: position) { return device }
        }
        return nil
    }

    /// Alle Kameras einer Seite; zuerst die, für die Apple den Kinomodus vorsieht.
    private static func all(_ position: AVCaptureDevice.Position) -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType] = position == .front
            ? [.builtInTrueDepthCamera, .builtInWideAngleCamera, .builtInUltraWideCamera]
            : [.builtInDualWideCamera, .builtInTripleCamera, .builtInDualCamera, .builtInWideAngleCamera, .builtInTelephotoCamera, .builtInUltraWideCamera]
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position).devices
        return types.flatMap { type in found.filter { $0.deviceType == type } }
    }

    /// Kameras, für die iOS ein Format mit Apples Kinomodus nennt.
    @available(iOS 26.0, *)
    static func blurCandidates(_ position: AVCaptureDevice.Position) -> [AVCaptureDevice] {
        all(position).filter { device in device.formats.contains { $0.isCinematicVideoCaptureSupported } }
    }

    /// Passende Formate: Full HD in normalen Farben zuerst, danach alle übrigen.
    @available(iOS 26.0, *)
    static func blurFormats(_ device: AVCaptureDevice) -> [AVCaptureDevice.Format] {
        let formats = device.formats.filter { $0.isCinematicVideoCaptureSupported }
        let preferred = formats.filter { format in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let kind = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            return size.width == 1920 && size.height == 1080 && kind == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        return preferred + formats.filter { !preferred.contains($0) }
    }

    /// Kurzer Bericht: iPhone-Modell, iOS und je Kamera die Zahl der Formate mit Kinomodus.
    static func blurReport() -> String {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
        var lines = ["\(model) · iOS \(UIDevice.current.systemVersion)"]
        for position in [AVCaptureDevice.Position.back, .front] {
            for device in all(position) {
                var count = "–"
                if #available(iOS 26.0, *) { count = String(device.formats.filter { $0.isCinematicVideoCaptureSupported }.count) }
                let name = device.deviceType.rawValue.replacingOccurrences(of: "AVCaptureDeviceTypeBuiltIn", with: "")
                lines.append("\(position == .back ? "B" : "F") \(name): \(count)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func wideFactor(_ device: AVCaptureDevice) -> CGFloat {
        let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        guard hasUltraWide, let first = device.virtualDeviceSwitchOverVideoZoomFactors.first else { return 1 }
        return CGFloat(truncating: first)
    }

    /// Knöpfe für den Zoom, z. B. 0,5 · 1 · 2 · 5.
    static func lenses(_ device: AVCaptureDevice, wideFactor: CGFloat) -> [CGFloat] {
        var values: Set<CGFloat> = [1, 2]
        let smallest = device.minAvailableVideoZoomFactor / wideFactor
        if smallest < 0.95 { values.insert((smallest * 10).rounded() / 10) }
        for factor in device.virtualDeviceSwitchOverVideoZoomFactors {
            let shown = (CGFloat(truncating: factor) / wideFactor * 10).rounded() / 10
            if shown > 2 { values.insert(shown) }
        }
        let largest = device.maxAvailableVideoZoomFactor / wideFactor
        return values.filter { $0 <= largest }.sorted()
    }
}
