import SwiftUI
import AVFoundation
import Combine
import UIKit
import FirebaseAuth

/// Was gerade bearbeitet wird.
enum CreateMedia: Equatable {
    case video(URL)
    case photo(Data)
}

/// Bearbeiten wie bei TikTok: Sound oben, rechts Schneiden/Text/Sticker/Filter/Stimme, unten „Deine Story“ und „Weiter“.
struct ClipEditorScreen: View {
    @Binding var media: CreateMedia
    @Binding var soundURL: URL?
    @Binding var soundTitle: String
    @Binding var soundSourceVideoId: String?
    @Binding var soundSourceUid: String?
    @Binding var soundSourceUsername: String?
    @Binding var samples: [RideStickerSample]
    let onBack: () -> Void
    let onNext: (CreateMedia) -> Void
    let onStoryDone: () -> Void

    @State private var overlays: [CreateOverlay] = []
    @State private var filter: VideoFilter = .none
    @State private var voiceURL: URL?
    @State private var recorder: AVAudioRecorder?
    @State private var player = AVPlayer()
    @State private var loopObserver: NSObjectProtocol?
    @State private var aspect: CGFloat = 9.0 / 16.0
    @State private var showTrim = false
    @State private var showSounds = false
    @State private var showText = false
    @State private var showStickers = false
    @State private var showTempoStyles = false
    @State private var askRemoveTempo = false
    @ObservedObject private var tempoLook = RideStickerLook.shared
    @State private var selected: UUID?
    @State private var baseScale: CGFloat?
    @State private var baseRotation: Double?
    @State private var loadingSticker = false
    @State private var textDraft = ""
    @State private var working = false
    @State private var message: String?
    /// Mikrofonton des Videos: ohne Auswahl an, solange kein Sound gewählt ist (wie bisher).
    @State private var micChoice: Bool?
    @State private var micVolume = 1.0
    @State private var soundVolume = 1.0
    @State private var soundPlayer = AVPlayer()
    @State private var showMix = false

    private var micOn: Bool { micChoice ?? (soundURL == nil) }

    private var isVideo: Bool { if case .video = media { return true }; return false }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                canvas
                controls
            }
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
            bottomButtons
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task(id: media) { await prepare() }
        .onDisappear { stopVoice(); player.pause(); soundPlayer.pause(); removeLoop() }
        .onReceive(player.publisher(for: \.timeControlStatus)) { status in
            if status == .playing && soundURL != nil { soundPlayer.play() } else { soundPlayer.pause() }
        }
        .onChange(of: soundURL) { _ in loadSound() }
        .onChange(of: micChoice) { _ in applyVolumes() }
        .onChange(of: micVolume) { _ in applyVolumes() }
        .onChange(of: soundVolume) { _ in applyVolumes() }
        .sheet(isPresented: $showMix) {
            AudioMixSheet(micOn: Binding(get: { micOn }, set: { micChoice = $0 }), micVolume: $micVolume,
                          soundVolume: $soundVolume, hasSound: soundURL != nil)
        }
        .onChange(of: filter) { _ in applyFilter() }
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
        .alert(featureText("Text hinzufügen", "Add text"), isPresented: $showText) {
            TextField(featureText("Dein Text", "Your text"), text: $textDraft)
            Button(featureText("Hinzufügen", "Add")) {
                let value = textDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { overlays.append(CreateOverlay.label(String(value.prefix(80)))) }
                textDraft = ""
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { textDraft = "" }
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
                    case .photo(let data):
                        if let image = UIImage(data: OverlayRenderer.photo(data, overlays: [], filter: filter) ?? data) {
                            Image(uiImage: image).resizable().scaledToFit()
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

    private var controls: some View {
        VStack {
            HStack(alignment: .top) {
                Button(action: onBack) { Image(systemName: "chevron.left").font(.title2.weight(.semibold)).frame(width: 44, height: 44) }
                    .accessibilityLabel(featureText("Zurück", "Back"))
                Spacer()
                if isVideo {
                    SoundPill(title: soundURL == nil ? nil : soundTitle, onPick: { player.pause(); showSounds = true }, onRemove: { soundURL = nil; soundTitle = ""; soundSourceVideoId = nil; soundSourceUid = nil; soundSourceUsername = nil })
                }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            HStack(alignment: .top) {
                Spacer()
                VStack(spacing: RVSpacing.l) {
                    if isVideo { CreateTool(icon: "slider.horizontal.3", title: featureText("Ton", "Audio")) { showMix = true } }
                    if isVideo { CreateTool(icon: "scissors", title: featureText("Schneiden", "Trim")) { stopVoice(); player.pause(); showTrim = true } }
                    CreateTool(icon: "textformat", title: "Text") { showText = true }
                    CreateTool(icon: "face.smiling", title: "Sticker") { player.pause(); showStickers = true }
                    CreateTool(icon: "camera.filters", title: filter == .none ? featureText("Filter", "Filter") : filter.title, active: filter != .none) {
                        let all = VideoFilter.allCases
                        let index = all.firstIndex(of: filter) ?? 0
                        filter = all[(index + 1) % all.count]
                    }
                    if isVideo {
                        CreateTool(icon: recorder == nil ? "mic" : "stop.circle.fill", title: recorder == nil ? featureText("Stimme", "Voice") : featureText("Stopp", "Stop"), active: voiceURL != nil || recorder != nil) {
                            if recorder == nil { Task { await startVoice() } } else { stopVoice() }
                        }
                        if voiceURL != nil && recorder == nil {
                            CreateTool(icon: "trash", title: featureText("Stimme löschen", "Delete voice")) { voiceURL = nil }
                        }
                    }
                }
            }
            Spacer()
            if !overlays.isEmpty {
                Text(featureText("Ziehen zum Verschieben, zwei Finger für Größe und Drehung.", "Drag to move, use two fingers to resize and rotate."))
                    .font(.caption2).shadow(radius: 3)
            }
        }
        .foregroundColor(.white)
        .padding(RVSpacing.m)
        .disabled(working)
    }

    private var bottomButtons: some View {
        HStack(spacing: RVSpacing.m) {
            if !isVideo {
                Button { Task { await publishStory() } } label: {
                    Text(featureText("Deine Story", "Your story")).font(.headline).foregroundColor(.black)
                        .frame(maxWidth: .infinity).frame(height: 50).background(Color.white, in: Capsule())
                }
            }
            Button { Task { await finish() } } label: {
                ZStack {
                    if working { ProgressView().tint(AppColor.onBrand) }
                    else { Text(featureText("Weiter", "Next")).font(.headline).foregroundColor(AppColor.onBrand) }
                }
                .frame(maxWidth: .infinity).frame(height: 50).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(RVSpacing.m)
        .disabled(working || recorder != nil)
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
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.85), radius: 4)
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
        .onTapGesture { selected = overlay.id }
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
            return
        }
        let asset = AVURLAsset(url: url)
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let natural = try? await track.load(.naturalSize), let transform = try? await track.load(.preferredTransform) {
            let turned = CGRect(origin: .zero, size: natural).applying(transform)
            if turned.height != 0 { aspect = abs(turned.width / turned.height) }
        }
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        loadSound()
        applyFilter()
        removeLoop()
        loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in
            player.seek(to: .zero)
            soundPlayer.seek(to: .zero)
            player.play()
        }
        player.play()
    }

    private func loadSound() {
        soundPlayer.replaceCurrentItem(with: soundURL.map { AVPlayerItem(url: $0) })
        applyVolumes()
        if soundURL != nil && player.timeControlStatus == .playing { soundPlayer.play() }
    }

    private func applyVolumes() {
        player.volume = micOn ? Float(micVolume) : 0
        soundPlayer.volume = Float(soundVolume)
    }

    private func removeLoop() {
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
    }

    private func applyFilter() {
        if isVideo, let item = player.currentItem { item.videoComposition = filter.composition(for: item.asset) }
    }

    // MARK: Sprachaufnahme

    @MainActor private func startVoice() async {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            message = featureText("Erlaube das Mikrofon in den Einstellungen.", "Allow microphone access in Settings.")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try AVAudioSession.sharedInstance().setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1]
            let next = try AVAudioRecorder(url: url, settings: settings)
            player.isMuted = true
            soundPlayer.isMuted = true
            await player.seek(to: .zero)
            player.play()
            next.record()
            recorder = next
            voiceURL = url
        } catch {
            message = featureText("Die Aufnahme konnte nicht starten.", "Recording could not start.")
        }
    }

    private func stopVoice() {
        guard let active = recorder else { return }
        active.stop()
        recorder = nil
        player.isMuted = false
        soundPlayer.isMuted = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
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
                let mic = micOn ? micVolume : 0
                if filter != .none || soundURL != nil || mic < 1 {
                    let seconds = try await AVURLAsset(url: url).load(.duration).seconds
                    current = try await VideoEditor.export(url: url, edit: VideoEdit(start: 0, end: seconds, speed: 1, filter: filter, soundURL: soundURL, micVolume: mic, soundVolume: soundVolume))
                }
                return .video(try await OverlayRenderer.video(current, overlays: overlays, samples: samples, voice: voiceURL))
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
        guard let uid = Auth.auth().currentUser?.uid, case .photo(let data)? = await render() else {
            message = featureText("Die Bearbeitung konnte nicht gespeichert werden.", "Your edit could not be saved.")
            return
        }
        do {
            try await StoryRepository().publish(data, expectedUid: uid)
            onStoryDone()
        } catch {
            message = featureText("Story konnte nicht veröffentlicht werden. Prüfe die Verbindung und dein Tageslimit (10).", "Could not publish story. Check your connection and daily limit (10).")
        }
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
