import SwiftUI
import AVFoundation
import Combine
import UIKit
import FirebaseAuth
import FirebaseFunctions

/// Was gerade bearbeitet wird.
enum CreateMedia: Equatable {
    case video(URL)
    case photo(Data)
}

/// Bearbeiten wie bei TikTok: Sound oben, rechts Schneiden/Text/Sticker/Filter/Nachvertonen, unten „Deine Story“ und „Weiter“.
struct ClipEditorScreen: View {
    @Binding var media: CreateMedia
    @Binding var soundURL: URL?
    @Binding var soundTitle: String
    @Binding var soundSourceVideoId: String?
    @Binding var soundSourceUid: String?
    @Binding var soundSourceUsername: String?
    @Binding var samples: [RideStickerSample]
    // Gehören dem Ablauf, damit „Zurück“ von der Beschreibung die Bearbeitung nicht verwirft.
    @Binding var overlays: [CreateOverlay]
    @Binding var filter: VideoFilter
    @Binding var voiceURL: URL?
    @Binding var voiceVolume: Double
    @Binding var soundVolume: Double
    let onBack: () -> Void
    let onNext: (CreateMedia) -> Void
    let onStoryDone: () -> Void

    @State private var recorder: AVAudioRecorder?
    /// Zwischen Antippen und Beginn der Aufnahme, damit ein zweiter Tipp nichts doppelt startet.
    @State private var startingVoice = false
    @State private var voicePlayer = AVPlayer()
    /// Lautstärken vor dem Nachvertonen; nach dem Löschen der Stimme gelten sie wieder.
    @State private var volumesBeforeVoice: VoiceFreeVolumes?
    /// Hat das Video eine eigene Tonspur? Mit Sound aufgenommene Videos haben keine.
    @State private var hasOriginalAudio = true
    @State private var player = AVPlayer()
    @State private var loopObserver: NSObjectProtocol?
    @State private var aspect: CGFloat = 9.0 / 16.0
    @State private var showTrim = false
    @State private var showSounds = false
    @State private var textEdit: TextDraft?
    @State private var showFilters = false
    @State private var photoPreview: UIImage?
    /// Länge des Videos in Sekunden (0, solange unbekannt).
    @State private var seconds: Double = 0
    /// Text der laufenden Hintergrundarbeit.
    @State private var progressText = ""
    @State private var showStickers = false
    @State private var showTempoStyles = false
    @State private var askRemoveTempo = false
    @ObservedObject private var tempoLook = RideStickerLook.shared
    @State private var selected: UUID?
    @State private var baseScale: CGFloat?
    @State private var baseRotation: Double?
    @State private var loadingSticker = false
    @State private var working = false
    @State private var message: String?
    /// Lautstärke von Mikrofon bzw. Originalton; ohne eigene Wahl 100 %, mit gewähltem Sound 0 %.
    @Binding var micLevel: Double?
    @State private var soundPlayer = AVPlayer()
    @State private var showMix = false

    private var micVolume: Double { micLevel ?? (soundURL == nil ? 1 : 0) }

    private struct VoiceFreeVolumes {
        let mic: Double?
        let sound: Double
    }

    private var isRecordingVoice: Bool { recorder != nil || startingVoice }

    private var isVideo: Bool { if case .video = media { return true }; return false }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                canvas.allowsHitTesting(!isRecordingVoice)
                observedControls
                if working {
                    VStack(spacing: RVSpacing.m) {
                        ProgressView().tint(.white).scaleEffect(1.3)
                        Text(progressText).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    }
                    .padding(RVSpacing.xl)
                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
            bottomButtons
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task(id: media) { await prepare() }
        .onDisappear { stopVoice(); player.pause(); soundPlayer.pause(); voicePlayer.pause(); removeLoop() }
        .onReceive(player.publisher(for: \.timeControlStatus)) { status in
            if status == .playing && soundURL != nil { soundPlayer.play() } else { soundPlayer.pause() }
            if status == .playing && voiceURL != nil && recorder == nil { voicePlayer.play() } else { voicePlayer.pause() }
        }
        .onChange(of: soundURL) { url in
            // Ohne Sound gilt wieder der Originalton in voller Lautstärke.
            if url == nil { micLevel = nil }
            loadSound()
        }
        .onChange(of: micLevel) { _ in applyVolumes() }
        .onChange(of: soundVolume) { _ in applyVolumes() }
        .sheet(isPresented: $showMix) {
            AudioMixSheet(micVolume: Binding(get: { micVolume }, set: { micLevel = $0 }),
                          soundVolume: $soundVolume,
                          voiceVolume: Binding(get: { voiceVolume }, set: { voiceVolume = $0; voicePlayer.volume = Float($0) }),
                          hasOriginal: hasOriginalAudio, hasSound: soundURL != nil, hasVoice: voiceURL != nil)
        }
        .onChange(of: filter) { _ in applyFilter(); Task { await updatePhotoPreview() } }
        .sheet(item: $textEdit, onDismiss: { player.play() }) { draft in
            TextOverlaySheet(draft: draft) { result in apply(result) }
        }
        .sheet(isPresented: $showSounds, onDismiss: { player.play() }) {
            VideoSoundPicker { url, title, sourceVideoId, sourceUid, sourceUsername in
                soundURL = url; soundTitle = title
                soundSourceVideoId = sourceVideoId; soundSourceUid = sourceUid; soundSourceUsername = sourceUsername
            }
        }
        .fullScreenCover(isPresented: $showTrim) {
            if case .video(let url) = media {
                VideoEditorView(url: url, onCancel: { showTrim = false; player.play() }) { edited in
                    showTrim = false
                    // Nach dem Schneiden passt der Tempo-Verlauf nicht mehr zur Zeitachse.
                    samples = []
                    media = .video(edited)
                }
            }
        }
        .confirmationDialog(featureText("Tempo-Sticker", "Speed sticker"), isPresented: $askRemoveTempo, titleVisibility: .visible) {
            Button(featureText("Sticker löschen", "Delete sticker"), role: .destructive) { samples = [] }
            Button(featureText("Anderes Design", "Change style")) { showTempoStyles = true }
        }
        .sheet(isPresented: $showTempoStyles) {
            RideStickerSheet(active: true, onPick: {}, onOff: { samples = [] })
        }
        .sheet(isPresented: $showStickers, onDismiss: { player.play() }) {
            // Dieselben Sticker wie in den Kommentaren (GIPHY und eigene).
            CommentStickerPicker { sticker in
                showStickers = false
                Task { await addSticker(sticker.id) }
            }
            .presentationDetents([.medium, .large])
        }
        .alert(featureText("Bearbeiten", "Edit"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let frame = AVMakeRect(aspectRatio: CGSize(width: aspect, height: 1), insideRect: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                Color(white: 0.05)
                Group {
                    switch media {
                    case .video: PreviewPlayer(player: player)
                    case .photo:
                        if let photoPreview {
                            Image(uiImage: photoPreview).resizable().scaledToFit()
                        }
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)

                ForEach(overlays) { overlay in
                    overlayView(overlay, in: frame)
                }
                if loadingSticker { ProgressView().tint(.white).position(x: frame.midX, y: frame.midY) }
                if let first = samples.first {
                    // Antippen öffnet die Ausführungen, Ziehen verschiebt.
                    RideStickerBadge(sample: samples.last ?? first)
                        .contentShape(Rectangle())
                        .onTapGesture { askRemoveTempo = true }
                        .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("canvas")).onChanged { value in
                            tempoLook.position = CGPoint(x: min(1, max(0, (value.location.x - frame.minX) / max(1, frame.width))),
                                                         y: min(1, max(0, (value.location.y - frame.minY) / max(1, frame.height))))
                        })
                        .position(x: frame.minX + frame.width * tempoLook.position.x, y: frame.minY + frame.height * tempoLook.position.y)
                }
            }
            .coordinateSpace(name: "canvas")
        }
    }

    /// Beim Einsprechen: Kopfhörer an- oder abgesteckt, App in den Hintergrund gelegt.
    private var observedControls: some View {
        let center = NotificationCenter.default
        let route = center.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)
        let background = center.publisher(for: UIApplication.didEnterBackgroundNotification)
        return controls
            .onReceive(route) { _ in if recorder != nil { muteForVoice() } }
            .onReceive(background) { _ in
                guard recorder != nil else { return }
                stopVoice()
                player.pause()
                voicePlayer.pause()
            }
    }

    private var controls: some View {
        VStack {
            HStack(alignment: .top) {
                Button(action: onBack) { Image(systemName: "chevron.left").font(.title2.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(featureText("Zurück", "Back"))
                Spacer()
                if isVideo {
                    SoundPill(title: soundURL == nil ? nil : soundTitle, onPick: { player.pause(); showSounds = true }, onRemove: { soundURL = nil; soundTitle = ""; soundSourceVideoId = nil; soundSourceUid = nil; soundSourceUsername = nil })
                        .disabled(isRecordingVoice)
                }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            HStack(alignment: .top) {
                Spacer()
                VStack(spacing: RVSpacing.l) {
                    // Beim Einsprechen läuft das Video durch; andere Werkzeuge würden es anhalten.
                    if !isRecordingVoice { editTools }
                    if isVideo { voiceTools }
                }
            }
            Spacer()
            if recorder != nil {
                voiceHint
            } else if showFilters {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RVSpacing.s) {
                        ForEach(VideoFilter.allCases) { item in
                            RidiverseChip(title: item.title, isSelected: filter == item, large: true) { filter = item; RVHaptic.light() }
                        }
                    }
                }
            } else if !overlays.isEmpty {
                Text(featureText("Ziehen zum Verschieben, zwei Finger für Größe und Drehung. Gewählten Text erneut antippen zum Ändern.",
                                 "Drag to move, use two fingers to resize and rotate. Tap a selected text again to edit it."))
                    .font(.caption2).multilineTextAlignment(.center).shadow(radius: 3)
            }
            if isVideo && seconds > 0 {
                Text(durationText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.xs)
                    .background(Color.black.opacity(0.5), in: Capsule())
            }
        }
        .foregroundColor(.white)
        .padding(RVSpacing.m)
        .disabled(working)
    }

    @ViewBuilder private var editTools: some View {
        if isVideo { CreateTool(icon: "slider.horizontal.3", title: featureText("Ton", "Audio")) { showMix = true } }
        if isVideo { CreateTool(icon: "scissors", title: featureText("Schneiden", "Trim")) { player.pause(); showTrim = true } }
        CreateTool(icon: "textformat", title: "Text") { player.pause(); textEdit = TextDraft() }
        CreateTool(icon: "face.smiling", title: "Sticker") { player.pause(); showStickers = true }
        CreateTool(icon: "camera.filters", title: filter == .none ? featureText("Filter", "Filter") : filter.title, active: filter != .none) {
            showFilters.toggle()
            RVHaptic.light()
        }
    }

    /// Nachvertonen: über das laufende Video sprechen, neu aufnehmen oder löschen.
    @ViewBuilder private var voiceTools: some View {
        if recorder != nil {
            CreateTool(icon: "stop.circle.fill", title: featureText("Stopp", "Stop"), active: true) { stopVoice() }
        } else {
            CreateTool(icon: "mic.fill", title: voiceTitle, active: voiceURL != nil) { Task { await startVoice() } }
                .disabled(startingVoice)
            if voiceURL != nil {
                CreateTool(icon: "trash", title: featureText("Stimme löschen", "Delete voice")) { deleteVoice() }
            }
        }
    }

    private var voiceTitle: String {
        voiceURL == nil ? featureText("Nachvertonen", "Voiceover") : featureText("Neu sprechen", "Redo voice")
    }

    private var voiceHint: some View {
        Label(featureText("Sprich jetzt. Am Ende des Videos stoppt die Aufnahme von selbst.", "Speak now. Recording stops by itself at the end of the video."), systemImage: "mic.fill")
            .font(.caption.weight(.bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .background(AppColor.heart.opacity(0.85), in: Capsule())
    }

    private var bottomButtons: some View {
        HStack(spacing: RVSpacing.m) {
            if canStory {
                Button { startWork(featureText("Story wird vorbereitet …", "Preparing story …")); Task { await publishStory() } } label: {
                    Text(featureText("Deine Story", "Your story")).font(.headline).foregroundColor(.black)
                        .frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: Capsule())
                }
            }
            Button { startWork(featureText("Wird erstellt …", "Rendering …")); Task { await finish() } } label: {
                ZStack {
                    Text(featureText("Weiter", "Next")).font(.headline).foregroundColor(AppColor.onBrand)
                }
                .frame(maxWidth: .infinity).frame(height: 50).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(RVSpacing.m)
        .disabled(working || isRecordingVoice)
        .opacity(working ? 0.5 : 1)
    }

    private var canStory: Bool {
        !isVideo || (seconds > 0 && seconds <= StoryVideoExport.maxSeconds + 0.5)
    }

    private var durationText: String {
        let total = Int(seconds.rounded())
        let length = String(format: "%d:%02d", total / 60, total % 60)
        return canStory ? length : length + " · " + featureText("Story bis 15 Sek.: erst schneiden", "Stories up to 15 s: trim first")
    }

    /// Sofortige Rückmeldung beim Antippen, bevor die Arbeit beginnt.
    private func startWork(_ text: String) {
        progressText = text
        working = true
        showFilters = false
        RVHaptic.light()
    }

    private func apply(_ draft: TextDraft) {
        if let id = draft.overlayId {
            update(id) { $0.text = draft.text; $0.color = draft.color; $0.boxed = draft.boxed }
        } else {
            var overlay = CreateOverlay.label(draft.text)
            overlay.color = draft.color
            overlay.boxed = draft.boxed
            overlays.append(overlay)
            selected = overlay.id
        }
    }

    @MainActor private func updatePhotoPreview() async {
        guard case .photo(let data) = media else { return }
        let look = filter
        if photoPreview == nil { photoPreview = UIImage(data: data) }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            UIImage(data: OverlayRenderer.photo(data, overlays: [], filter: look) ?? data)
        }.value
        if look == filter { photoPreview = image }
    }

    // MARK: Texte und Sticker

    private func overlayView(_ overlay: CreateOverlay, in frame: CGRect) -> some View {
        let center = CGPoint(x: frame.minX + overlay.position.x * frame.width, y: frame.minY + overlay.position.y * frame.height)
        return Group {
            if let image = overlay.preview {
                StickerImage(image: image)
                    .frame(width: frame.width * overlay.scale, height: frame.width * overlay.scale * overlay.aspect)
            } else {
                Text(overlay.text)
                    .font(.system(size: frame.width * overlay.scale, weight: .heavy))
                    .foregroundColor(Color(uiColor: overlay.boxed ? overlay.color.contrast : overlay.color.uiColor))
                    .multilineTextAlignment(.center)
                    .shadow(color: overlay.boxed ? .clear : (overlay.color == .black ? Color.white : Color.black).opacity(0.85), radius: 4)
                    .padding(overlay.boxed ? frame.width * overlay.scale * 0.3 : 0)
                    .background(overlay.boxed ? Color(uiColor: overlay.color.uiColor) : Color.clear,
                                in: RoundedRectangle(cornerRadius: frame.width * overlay.scale * 0.25))
                    .frame(maxWidth: frame.width * 0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(RVSpacing.s)
        // Ganze Fläche antippbar: das Stickerbild selbst nimmt keine Berührungen an.
        .contentShape(Rectangle())
        .overlay {
            if selected == overlay.id {
                RoundedRectangle(cornerRadius: RVRadius.s).stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            }
        }
        .overlay(alignment: .topLeading) {
            if selected == overlay.id {
                Button { overlays.removeAll { $0.id == overlay.id } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.heavy)).foregroundColor(.white).frame(width: 28, height: 28).background(AppColor.heart, in: Circle())
                }
                .offset(x: -14, y: -14)
                .accessibilityLabel(featureText("Löschen", "Delete"))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if selected == overlay.id {
                // Griff: Abstand zur Mitte bestimmt die Größe.
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption.weight(.heavy)).foregroundColor(.black)
                    .frame(width: 28, height: 28).background(Color.white, in: Circle())
                    .offset(x: 14, y: 14)
                    .gesture(DragGesture(coordinateSpace: .named("canvas"))
                        .onChanged { value in
                            let start = max(10, hypot(value.startLocation.x - center.x, value.startLocation.y - center.y))
                            let now = hypot(value.location.x - center.x, value.location.y - center.y)
                            if baseScale == nil { baseScale = overlay.scale }
                            update(overlay.id) { $0.scale = clampScale((baseScale ?? overlay.scale) * now / start, text: $0.preview == nil) }
                        }
                        .onEnded { _ in baseScale = nil })
            }
        }
        .rotationEffect(.radians(overlay.rotation))
        .position(center)
        .onTapGesture {
            if selected == overlay.id && overlay.preview == nil {
                player.pause()
                textEdit = TextDraft(overlayId: overlay.id, text: overlay.text, color: overlay.color, boxed: overlay.boxed)
            }
            selected = overlay.id
        }
        .gesture(DragGesture(coordinateSpace: .named("canvas")).onChanged { value in
            selected = overlay.id
            update(overlay.id) {
                $0.position = CGPoint(x: min(1, max(0, (value.location.x - frame.minX) / max(1, frame.width))),
                                      y: min(1, max(0, (value.location.y - frame.minY) / max(1, frame.height))))
            }
        })
        .simultaneousGesture(MagnificationGesture()
            .onChanged { value in
                if baseScale == nil { baseScale = overlay.scale }
                update(overlay.id) { $0.scale = clampScale((baseScale ?? overlay.scale) * value, text: $0.preview == nil) }
            }
            .onEnded { _ in baseScale = nil })
        .simultaneousGesture(RotationGesture()
            .onChanged { value in
                if baseRotation == nil { baseRotation = overlay.rotation }
                update(overlay.id) { $0.rotation = (baseRotation ?? overlay.rotation) + value.radians }
            }
            .onEnded { _ in baseRotation = nil })
    }

    private func update(_ id: UUID, _ change: (inout CreateOverlay) -> Void) {
        guard let index = overlays.firstIndex(where: { $0.id == id }) else { return }
        change(&overlays[index])
    }

    private func clampScale(_ value: CGFloat, text: Bool) -> CGFloat {
        text ? min(0.2, max(0.03, value)) : min(0.95, max(0.08, value))
    }

    /// Lädt den Sticker einmal vollständig; beim Speichern wird er fest ins Video bzw. Foto gerendert.
    @MainActor private func addSticker(_ id: String) async {
        loadingSticker = true
        defer { loadingSticker = false }
        do {
            let address = try await StickerLibraryRepository.shared.media(id)
            guard let url = URL(string: address) else { throw URLError(.badURL) }
            let data = try await StickerLibraryRepository.download(url, maxBytes: 5_000_000)
            guard let overlay = CreateOverlay.sticker(data) else { throw URLError(.cannotDecodeContentData) }
            overlays.append(overlay)
            selected = overlay.id
        } catch {
            message = featureText("Der Sticker konnte nicht geladen werden.", "The sticker could not be loaded.")
        }
    }

    // MARK: Vorschau

    @MainActor private func prepare() async {
        guard case .video(let url) = media else {
            if case .photo(let data) = media, let image = UIImage(data: data), image.size.height > 0 { aspect = image.size.width / image.size.height }
            await updatePhotoPreview()
            return
        }
        let asset = AVURLAsset(url: url)
        let length = (try? await asset.load(.duration).seconds) ?? 0
        seconds = length.isFinite ? length : 0
        if let tracks = try? await asset.loadTracks(withMediaType: .audio) { hasOriginalAudio = !tracks.isEmpty }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let natural = try? await track.load(.naturalSize), let transform = try? await track.load(.preferredTransform) {
            let turned = CGRect(origin: .zero, size: natural).applying(transform)
            if turned.height != 0 { aspect = abs(turned.width / turned.height) }
        }
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        loadSound()
        // Nach „Zurück“ von der Beschreibung ist die Sprachaufnahme noch da, der Player aber neu.
        if let voiceURL { voicePlayer.replaceCurrentItem(with: AVPlayerItem(url: voiceURL)); applyVolumes() }
        applyFilter()
        removeLoop()
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in
            // Die Sprachaufnahme reicht höchstens bis zum Ende des Videos.
            Task { @MainActor in
                if recorder != nil { stopVoice() } else { replay() }
            }
        }
        replay()
    }

    /// Video, Musik und Stimme gemeinsam von vorn.
    private func replay() {
        player.seek(to: .zero)
        rewindTracks()
        player.play()
        if voiceURL != nil && recorder == nil { voicePlayer.play() }
    }

    private func rewindTracks() {
        soundPlayer.seek(to: .zero)
        voicePlayer.seek(to: .zero)
    }

    private func loadSound() {
        soundPlayer.replaceCurrentItem(with: soundURL.map { AVPlayerItem(url: $0) })
        applyVolumes()
        if soundURL != nil && player.timeControlStatus == .playing { soundPlayer.play() }
    }

    private func applyVolumes() {
        player.volume = Float(micVolume)
        soundPlayer.volume = Float(soundVolume)
        voicePlayer.volume = Float(voiceVolume)
    }

    private func removeLoop() {
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
    }

    private func applyFilter() {
        if isVideo, let item = player.currentItem { item.videoComposition = filter.composition(for: item.asset) }
    }

    // MARK: Nachvertonen

    /// Ohne Kopfhörer bleibt die App beim Einsprechen stumm, sonst nähme das Mikrofon Video und Musik mit auf.
    private func muteForVoice() {
        let silent = !CameraModel.headphonesConnected
        player.isMuted = silent
        soundPlayer.isMuted = silent
    }

    private func unmute() {
        player.isMuted = false
        soundPlayer.isMuted = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    private func deleteVoice() {
        voicePlayer.pause()
        voicePlayer.replaceCurrentItem(with: nil)
        voiceURL = nil
        voiceVolume = 1
        if let before = volumesBeforeVoice {
            micLevel = before.mic
            soundVolume = before.sound
            volumesBeforeVoice = nil
        } else {
            // Nach „Zurück“ von der Beschreibung sind die alten Werte weg: Standard.
            micLevel = nil
            soundVolume = 1
        }
    }

    @MainActor private func startVoice() async {
        guard recorder == nil, !startingVoice else { return }
        startingVoice = true
        defer { startingVoice = false }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            message = featureText("Erlaube das Mikrofon in den Einstellungen.", "Allow microphone access in Settings.")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try AVAudioSession.sharedInstance().setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
            let next = try AVAudioRecorder(url: url, settings: settings)
            next.prepareToRecord()
            showFilters = false
            player.pause()
            voicePlayer.pause()
            muteForVoice()
            await player.seek(to: .zero)
            rewindTracks()
            guard next.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = next
            player.play()
        } catch {
            unmute()
            player.play()
            message = featureText("Die Aufnahme konnte nicht starten.", "Recording could not start.")
        }
    }

    private func stopVoice() {
        guard let active = recorder else { return }
        active.stop()
        recorder = nil
        unmute()
        // Erste Stimme: Originalton und Musik leiser, damit man sie versteht. Unter „Ton“ frei änderbar.
        if voiceURL == nil {
            volumesBeforeVoice = VoiceFreeVolumes(mic: micLevel, sound: soundVolume)
            micLevel = min(micVolume, 0.35)
            soundVolume = min(soundVolume, 0.35)
        }
        voiceURL = active.url
        voicePlayer.replaceCurrentItem(with: AVPlayerItem(url: active.url))
        applyVolumes()
        replay()
    }

    // MARK: Fertigstellen

    @MainActor private func render() async -> CreateMedia? {
        switch media {
        case .photo(let data):
            if overlays.isEmpty && filter == .none { return media }
            return OverlayRenderer.photo(data, overlays: overlays, filter: filter).map { CreateMedia.photo($0) }
        case .video(let url):
            do {
                var current = url
                let mic = micVolume
                if filter != .none || soundURL != nil || mic < 1 {
                    let seconds = try await AVURLAsset(url: url).load(.duration).seconds
                    current = try await VideoEditor.export(url: url, edit: VideoEdit(start: 0, end: seconds, speed: 1, filter: filter, soundURL: soundURL, micVolume: mic, soundVolume: soundVolume))
                }
                return .video(try await OverlayRenderer.video(current, overlays: overlays, samples: samples, voice: voiceURL, voiceVolume: voiceVolume))
            } catch { return nil }
        }
    }

    @MainActor private func finish() async {
        working = true
        defer { working = false }
        player.pause()
        if let result = await render() { onNext(result) }
        else {
            message = featureText("Die Bearbeitung konnte nicht gespeichert werden.", "Your edit could not be saved.")
            player.play()
        }
    }

    @MainActor private func publishStory() async {
        working = true
        defer { working = false }
        player.pause()
        guard let uid = Auth.auth().currentUser?.uid, let result = await render() else {
            message = featureText("Die Bearbeitung konnte nicht gespeichert werden.", "Your edit could not be saved.")
            player.play()
            return
        }
        do {
            switch result {
            case .photo(let data):
                progressText = featureText("Story wird hochgeladen …", "Uploading story …")
                try await StoryRepository().publish(data, expectedUid: uid)
            case .video(let url):
                progressText = featureText("Video wird verkleinert …", "Compressing video …")
                let small = try await StoryVideoExport.video(from: url, start: 0)
                defer { try? FileManager.default.removeItem(at: small) }
                let poster = try await StoryVideoExport.poster(of: small)
                let data = try Data(contentsOf: small)
                progressText = featureText("Story wird hochgeladen …", "Uploading story …")
                try await StoryRepository().publishVideo(data, poster: poster, expectedUid: uid)
            }
            RVHaptic.success()
            onStoryDone()
        } catch {
            message = storyMessage(for: error)
            player.play()
        }
    }

    /// Ablehnungen des Servers (Länge, Format, Tageslimit) bringen ihren eigenen Text mit.
    private func storyMessage(for error: Error) -> String {
        let value = error as NSError
        if value.domain == FunctionsErrorDomain,
           value.code == FunctionsErrorCode.invalidArgument.rawValue || value.code == FunctionsErrorCode.resourceExhausted.rawValue {
            return value.localizedDescription
        }
        return featureText("Story konnte nicht veröffentlicht werden. Prüfe die Verbindung und dein Tageslimit (10).", "Could not publish story. Check your connection and daily limit (10).")
    }
}

/// Videovorschau ohne Bedienelemente; nutzt dieselbe Ebene wie der Feed.
private struct PreviewPlayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.avLayer.player = player
        view.avLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {}
}
