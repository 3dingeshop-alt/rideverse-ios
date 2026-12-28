import AVFoundation
import SwiftUI

/// Abspielstelle in Sekunden. Eigenes Objekt, damit beim Abspielen nur Zeitleiste und Uhr neu zeichnen, nicht der ganze Bildschirm.
@MainActor final class StudioClock: ObservableObject {
    @Published var time = 0.0
}

/// Zustand der Bearbeitung. Gehört dem Erstellen-Ablauf, damit „Zurück“ von der Beschreibung nichts verwirft.
@MainActor final class StudioModel: ObservableObject {
    @Published private(set) var project = ClipProject()
    @Published var sound: ChosenSound? { didSet { if sound != oldValue { soundChanged() } } }
    /// Foto statt Video.
    @Published private(set) var photo: Data?
    @Published private(set) var isPlaying = false
    @Published private(set) var aspect: CGFloat = 9.0 / 16.0
    @Published private(set) var hasOriginalAudio = false
    @Published private(set) var failed = false
    @Published private(set) var isRecordingVoice = false
    @Published private(set) var startingVoice = false
    /// Beim Kürzen: das Bild an der neuen Schnittkante.
    @Published private(set) var trimImage: UIImage?
    @Published private var undoStack: [ClipProject] = []
    @Published private var redoStack: [ClipProject] = []

    let clock = StudioClock()
    let player = AVPlayer()
    let thumbnails = ClipThumbnails()

    private let voice = VoiceRecorder()
    private var built: StudioComposition?
    private var builtStructure: ClipStructure?
    private var builtSound: URL?
    private var rebuildTask: Task<Void, Never>?
    private var adjusting = false
    private var adjustBase: ClipProject?
    nonisolated(unsafe) private var timeObserver: Any?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var seekTarget: Double?
    private var seeking = false
    /// Aufnahmen, die schon auf der Zeitleiste liegen.
    private var imported: Set<URL> = []

    var isVideo: Bool { photo == nil }
    var duration: Double { project.duration }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var micVolume: Double { project.micLevel ?? (sound == nil ? 1 : 0) }

    init() {
        player.actionAtItemEnd = .pause
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated { self?.reachedEnd(item) }
        }
        statusObserver = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let playing = self.player.timeControlStatus != .paused
                if self.isPlaying != playing { self.isPlaying = playing }
            }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    // MARK: Laden

    private func reset() {
        rebuildTask?.cancel()
        pause()
        project = ClipProject()
        undoStack = []
        redoStack = []
        photo = nil
        built = nil
        builtStructure = nil
        failed = false
        imported = []
        thumbnails.clear()
        clock.time = 0
        player.replaceCurrentItem(with: nil)
    }

    func open(photo data: Data) {
        reset()
        photo = data
        if let image = UIImage(data: data), image.size.height > 0 { aspect = image.size.width / image.size.height }
    }

    func open(video url: URL) async {
        reset()
        await append(video: url)
    }

    /// Hängt ein Video aus der Galerie an.
    func append(video url: URL) async {
        guard let seconds = try? await AVURLAsset(url: url).load(.duration).seconds, seconds.isFinite, seconds >= ClipProject.minimumClip else {
            failed = true
            return
        }
        change { $0.clips.append(TimelineClip(url: url, sourceDuration: seconds, start: 0, end: seconds)) }
    }

    /// Übernimmt die Aufnahmen der Kamera. Wer aus der Bearbeitung zurück zur Kamera geht, behält seine Bearbeitung;
    /// neue Aufnahmen kommen hinten dazu, gelöschte fallen weg.
    func open(recorded: [RecordedClip]) {
        let urls = Set(recorded.map(\.url))
        if photo != nil || imported.isDisjoint(with: urls) { reset() }
        let fresh = recorded.filter { !imported.contains($0.url) }
        let gone = imported.subtracting(urls)
        guard !fresh.isEmpty || !gone.isEmpty else { return }
        change { project in
            project.clips.removeAll { gone.contains($0.url) }
            project.clips += fresh.map { TimelineClip(url: $0.url, sourceDuration: $0.duration, start: 0, end: $0.duration, samples: $0.samples) }
            project.fitToDuration()
        }
        imported = urls
    }

    // MARK: Ändern

    /// Eine abgeschlossene Änderung, einzeln rückgängig zu machen.
    func change(_ edit: (inout ClipProject) -> Void) {
        var next = project
        edit(&next)
        guard next != project else { return }
        remember(project)
        project = next
        refresh()
    }

    /// Beginn einer laufenden Änderung (Ziehen, Regler). Zwischenstände landen nicht einzeln im Verlauf.
    private func beginAdjusting(pausing: Bool) {
        guard !adjusting else { return }
        if pausing { pause() }
        adjusting = true
        adjustBase = project
    }

    /// `pausing: false` lässt das Video weiterlaufen, damit man Lautstärken beim Einstellen hört.
    func adjust(pausing: Bool = true, _ edit: (inout ClipProject) -> Void) {
        beginAdjusting(pausing: pausing)
        var next = project
        edit(&next)
        guard next != project else { return }
        let look = next.filter != project.filter || next.filterStrength != project.filterStrength
        let volumes = next.micLevel != project.micLevel || next.soundVolume != project.soundVolume || next.voiceVolume != project.voiceVolume
        project = next
        if look || volumes { updateLook(picture: look) }
    }

    func endAdjusting() {
        guard adjusting else { return }
        adjusting = false
        trimImage = nil
        project.fitToDuration()
        if let adjustBase, adjustBase != project { remember(adjustBase) }
        adjustBase = nil
        refresh()
        if !isPlaying { seek(to: clock.time) }
    }

    private func remember(_ value: ClipProject) {
        undoStack = Array((undoStack + [value]).suffix(40))
        redoStack = []
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(project)
        project = last
        refresh()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        project = next
        refresh()
    }

    // MARK: Kürzen mit Bild an der Kante

    /// Vorderkante: Das Ende des Clips bleibt auf dem Bildschirm stehen, deshalb wandert die Abspielstelle mit.
    func trimStart(_ base: TimelineClip, by seconds: Double, baseTime: Double) {
        adjust { $0.trim(base.id, start: base.start + seconds * base.speed) }
        guard let now = project.clips.first(where: { $0.id == base.id }) else { return }
        clock.time = baseTime - (now.start - base.start) / base.speed
        trimImage = thumbnails.image(now.url, at: now.start)
    }

    func trimEnd(_ base: TimelineClip, by seconds: Double) {
        adjust { $0.trim(base.id, end: base.end + seconds * base.speed) }
        guard let now = project.clips.first(where: { $0.id == base.id }) else { return }
        trimImage = thumbnails.image(now.url, at: now.end)
    }

    // MARK: Vorschau

    private func soundChanged() {
        if sound == nil, project.micLevel != nil { project.micLevel = nil }
        refresh()
    }

    private func refresh() {
        guard isVideo else { return }
        project.clips.forEach { thumbnails.load($0.url, seconds: $0.sourceDuration) }
        if project.structure == builtStructure && sound?.url == builtSound { updateLook() } else { rebuild() }
    }

    /// Filter und Lautstärken ändern, ohne das Video neu zu laden.
    private func updateLook(picture: Bool = true) {
        guard let built, let item = player.currentItem else { return }
        if picture { item.videoComposition = preview(built) }
        item.audioMix = built.audioMix(project, hasSound: sound != nil)
    }

    private func preview(_ built: StudioComposition) -> AVVideoComposition {
        built.videoComposition(filter: project.filter, strength: project.filterStrength, longest: 1280)
    }

    private func rebuild() {
        rebuildTask?.cancel()
        let wanted = project
        let soundURL = sound?.url
        guard !wanted.clips.isEmpty else {
            pause()
            built = nil
            builtStructure = nil
            player.replaceCurrentItem(with: nil)
            clock.time = 0
            return
        }
        rebuildTask = Task { [weak self] in
            let result = try? await StudioComposition.build(wanted, sound: soundURL)
            guard !Task.isCancelled, let self else { return }
            guard let result else { self.failed = true; return }
            let resume = self.isPlaying
            self.failed = false
            self.built = result
            self.builtStructure = wanted.structure
            self.builtSound = soundURL
            self.aspect = result.size.width / max(1, result.size.height)
            self.hasOriginalAudio = result.hasOriginalAudio
            let item = AVPlayerItem(asset: result.composition)
            item.audioTimePitchAlgorithm = .spectral
            item.videoComposition = self.preview(result)
            item.audioMix = result.audioMix(self.project, hasSound: soundURL != nil)
            self.player.replaceCurrentItem(with: item)
            self.seekTarget = nil
            self.seeking = false
            self.seek(to: min(self.clock.time, self.duration))
            if resume { self.player.play() }
        }
    }

    // MARK: Abspielen

    private func tick(_ seconds: Double) {
        guard !adjusting, !seeking, seconds.isFinite, isPlaying else { return }
        clock.time = min(duration, max(0, seconds))
    }

    private func reachedEnd(_ item: AVPlayerItem?) {
        guard let item, item === player.currentItem else { return }
        if isRecordingVoice { stopVoice() }
        clock.time = duration
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard player.currentItem != nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        if clock.time >= duration - 0.05 { seek(to: 0) }
        player.play()
    }

    func pause() {
        player.pause()
        if isRecordingVoice { stopVoice() }
    }

    /// Springt zur Stelle; bei schnellem Ziehen zählt immer nur die letzte.
    func seek(to seconds: Double) {
        let target = min(max(0, seconds), max(0, duration))
        clock.time = target
        seekTarget = target
        if !seeking { nextSeek() }
    }

    private func nextSeek() {
        guard let target = seekTarget, let item = player.currentItem else { seeking = false; return }
        seekTarget = nil
        seeking = true
        // Am äußersten Ende gibt es kein Bild mehr.
        let time = StudioComposition.time(min(target, max(0, duration - 0.04)))
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem else { return }
                self.seeking = false
                if self.seekTarget != nil { self.nextSeek() }
            }
        }
    }

    // MARK: Nachvertonen

    /// Spricht ab der Abspielstelle ein. Liefert einen Fehlertext, wenn es nicht geht.
    func startVoice() async -> String? {
        guard !isRecordingVoice, !startingVoice, player.currentItem != nil else { return nil }
        startingVoice = true
        defer { startingVoice = false }
        player.pause()
        if duration - clock.time < 0.5 { seek(to: 0) }
        do { try await voice.prepare() } catch VoiceRecorder.Failure.denied {
            return featureText("Erlaube das Mikrofon in den Einstellungen.", "Allow microphone access in Settings.")
        } catch {
            return featureText("Die Aufnahme konnte nicht starten.", "Recording could not start.")
        }
        player.isMuted = !VoiceRecorder.headphonesConnected
        guard voice.begin() else {
            _ = voice.stop()
            player.isMuted = false
            return featureText("Die Aufnahme konnte nicht starten.", "Recording could not start.")
        }
        voiceStart = clock.time
        isRecordingVoice = true
        player.play()
        return nil
    }

    private var voiceStart = 0.0

    func stopVoice() {
        guard isRecordingVoice else { return }
        isRecordingVoice = false
        player.pause()
        player.isMuted = false
        guard let take = voice.stop() else { return }
        let first = project.voiceURL == nil
        let mic = micVolume
        change {
            $0.voiceURL = take.url
            $0.voiceStart = voiceStart
            $0.voiceDuration = take.duration
            // Damit man die Stimme versteht, werden Originalton und Musik einmalig leiser. Unter „Ton“ frei änderbar.
            if first {
                $0.micLevel = min(mic, 0.35)
                $0.soundVolume = min($0.soundVolume, 0.35)
            }
        }
        seek(to: voiceStart)
    }

    func deleteVoice() {
        change {
            $0.voiceURL = nil
            $0.voiceStart = 0
            $0.voiceDuration = 0
            $0.voiceVolume = 1
            $0.micLevel = nil
            $0.soundVolume = 1
        }
    }

    // MARK: Fertigstellen

    func render(progress: @escaping @MainActor (Double) -> Void) async throws -> UploadPreset {
        pause()
        if let photo {
            let look = project
            if look.overlays.isEmpty && look.filter == .none { return .image(photo) }
            let result = await Task.detached(priority: .userInitiated) {
                OverlayRenderer.photo(photo, overlays: look.overlays, filter: look.filter, strength: look.filterStrength)
            }.value
            guard let result else { throw StudioError.export }
            return .image(result)
        }
        // Der Bildschirm darf während des Speicherns nicht ausgehen, sonst bricht iOS das Rendern ab.
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        return .video(try await StudioExport.video(project, sound: sound?.url, progress: progress))
    }
}

/// Vorschaubilder der Clips für die Zeitleiste. Jede Datei wird einmal gelesen, höchstens 60 kleine Bilder.
@MainActor final class ClipThumbnails: ObservableObject {
    private struct Strip {
        let step: Double
        var images: [Int: UIImage] = [:]
    }
    @Published private var strips: [URL: Strip] = [:]

    func image(_ url: URL, at second: Double) -> UIImage? {
        guard let strip = strips[url] else { return nil }
        let index = Int(second / strip.step)
        // Solange das genaue Bild fehlt, das nächste davor.
        for candidate in stride(from: index, through: 0, by: -1) {
            if let image = strip.images[candidate] { return image }
        }
        return nil
    }

    func clear() { strips = [:] }

    func load(_ url: URL, seconds: Double) {
        guard strips[url] == nil, seconds > 0 else { return }
        let step = max(0.5, seconds / 60)
        strips[url] = Strip(step: step)
        let count = max(1, Int(ceil(seconds / step)))
        Task { [weak self] in
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 220, height: 220)
            generator.requestedTimeToleranceBefore = CMTime(seconds: step / 2, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: step / 2, preferredTimescale: 600)
            var ready: [Int: UIImage] = [:]
            for index in 0..<count {
                let time = CMTime(seconds: min(seconds - 0.05, (Double(index) + 0.5) * step), preferredTimescale: 600)
                if let picture = try? await generator.image(at: time).image { ready[index] = UIImage(cgImage: picture) }
                // In Schüben melden, damit die Zeitleiste nicht für jedes Bild neu zeichnet.
                if ready.count >= 6 || index == count - 1 {
                    guard let self else { return }
                    self.strips[url]?.images.merge(ready) { _, new in new }
                    ready = [:]
                }
            }
        }
    }
}
