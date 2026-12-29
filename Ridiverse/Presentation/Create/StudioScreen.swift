import SwiftUI
import AVFoundation
import UIKit
import FirebaseAuth
import FirebaseFunctions

/// Bearbeiten in einem Bildschirm: Vorschau, Zeitleiste und Werkzeuge. Gespeichert wird erst bei „Weiter“ oder „Deine Story“, genau einmal.
struct StudioScreen: View {
    @ObservedObject var model: StudioModel
    /// Höchstlänge dieses Kontos; geprüft wird beim Hochladen und auf dem Server.
    let maxSeconds: Double
    let onBack: () -> Void
    let onNext: (UploadPreset) -> Void
    let onStoryDone: () -> Void

    private enum Panel: Equatable { case filter, speed }

    @State private var selection: StudioSelection?
    @State private var panel: Panel?
    @State private var textEdit: TextDraft?
    @State private var showSounds = false
    @State private var showStickers = false
    @State private var showMix = false
    @State private var showGallery = false
    @State private var showTempoStyles = false
    @State private var photoPreview: UIImage?
    @State private var loadingSticker = false
    @State private var work: Work?
    @State private var workTask: Task<Void, Never>?
    @State private var message: String?

    private struct Work: Equatable {
        var title: String
        var progress: Double?
    }

    private var busy: Bool { work != nil }
    private var voiceActive: Bool { model.isRecordingVoice || model.startingVoice }

    var body: some View {
        layout
        .sheet(item: $textEdit) { draft in TextOverlaySheet(draft: draft) { apply($0) } }
        .sheet(isPresented: $showSounds) {
            VideoSoundPicker { url, title, videoId, uid, username in
                model.sound = ChosenSound(url: url, title: title, videoId: videoId, uid: uid, username: username)
            }
        }
        .sheet(isPresented: $showStickers) {
            // Dieselben Sticker wie in den Kommentaren (GIPHY und eigene).
            CommentStickerPicker { sticker in
                showStickers = false
                Task { await addSticker(sticker.id) }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showMix, onDismiss: { model.endAdjusting() }) { mixSheet }
        .sheet(isPresented: $showTempoStyles) {
            RideStickerSheet(active: true, onPick: {}, onOff: { removeTempo() })
        }
        .fullScreenCover(isPresented: $showGallery) {
            GalleryScreen(onClose: { showGallery = false }, onVideo: { url in
                showGallery = false
                Task { await model.append(video: url) }
            }, onPhoto: nil)
        }
        .alert(featureText("Bearbeiten", "Edit"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var layout: some View {
        VStack(spacing: 0) {
            topBar
            canvas
            if model.isVideo {
                transport
                ClipTimeline(model: model, selection: $selection)
                    .disabled(voiceActive)
                    .padding(.bottom, RVSpacing.s)
            }
            if let panel, !voiceActive { panelView(panel) }
            toolbar
            finishBar
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
        .overlay { if let work { workView(work) } }
        .environment(\.colorScheme, .dark)
        .task(id: photoLook) { await updatePhoto() }
        .onDisappear { model.pause(); workTask?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in model.pause() }
        .onChange(of: selection) { value in
            if panel == .speed, selectedClip == nil { panel = nil }
            if value != nil, panel == .filter { panel = nil }
        }
    }

    // MARK: Oben

    private var topBar: some View {
        HStack(spacing: RVSpacing.s) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(featureText("Zurück", "Back"))
            Spacer(minLength: 0)
            if model.isVideo {
                SoundPill(title: model.sound?.title, onPick: { model.pause(); showSounds = true }, onRemove: { model.sound = nil })
            }
            Spacer(minLength: 0)
            stepButton("arrow.uturn.backward", featureText("Rückgängig", "Undo"), enabled: model.canUndo) { model.undo() }
            stepButton("arrow.uturn.forward", featureText("Wiederholen", "Redo"), enabled: model.canRedo) { model.redo() }
        }
        .padding(.horizontal, RVSpacing.s)
        .disabled(busy || voiceActive)
    }

    private func stepButton(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button { selection = nil; action(); RVHaptic.light() } label: {
            Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 38, height: 44).contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: Vorschau

    private var canvas: some View {
        GeometryReader { proxy in
            let frame = AVMakeRect(aspectRatio: CGSize(width: max(0.1, model.aspect), height: 1), insideRect: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                Color.black
                    .contentShape(Rectangle())
                    .onTapGesture { if selection != nil { selection = nil } else if model.isVideo { model.toggle() } }
                picture
                    .frame(width: frame.width, height: frame.height)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .offset(x: frame.minX, y: frame.minY)
                    .allowsHitTesting(false)
                OverlayCanvas(model: model, selection: $selection, frame: frame,
                              onEditText: { edit($0) }, onTempo: { model.pause(); showTempoStyles = true })
                if loadingSticker { ProgressView().tint(.white).position(x: frame.midX, y: frame.midY) }
                if model.failed {
                    Text(featureText("Dieses Video lässt sich nicht öffnen. Vielleicht ist die Datei beschädigt oder kürzer als ein Moment. Geh zurück und wähle ein anderes.",
                                     "This video cannot be opened. The file may be damaged or too short. Go back and choose another one."))
                        .font(.footnote).multilineTextAlignment(.center).frame(width: max(0, frame.width - RVSpacing.xl)).position(x: frame.midX, y: frame.midY)
                }
                if model.isRecordingVoice { voiceHint.position(x: frame.midX, y: frame.minY + 30) }
            }
            .coordinateSpace(name: "canvas")
        }
        .allowsHitTesting(!busy && !voiceActive)
    }

    @ViewBuilder private var picture: some View {
        if model.isVideo {
            ZStack {
                StudioPlayerView(player: model.player)
                if let image = model.trimImage { Image(uiImage: image).resizable().scaledToFit().background(Color.black) }
            }
        } else if let photoPreview {
            Image(uiImage: photoPreview).resizable().scaledToFit()
        }
    }

    private var voiceHint: some View {
        Label(featureText("Sprich jetzt", "Speak now"), systemImage: "mic.fill")
            .font(.caption.weight(.bold))
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .background(AppColor.heart.opacity(0.9), in: Capsule())
    }

    // MARK: Abspielen

    private var transport: some View {
        HStack {
            StudioTimeLabel(clock: model.clock, total: model.duration, tooLong: model.duration > maxSeconds + 0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.toggle(); RVHaptic.light() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 52, height: 40).contentShape(Rectangle())
            }
            .disabled(voiceActive)
            .accessibilityLabel(model.isPlaying ? featureText("Pause", "Pause") : featureText("Abspielen", "Play"))
            Button { model.pause(); showGallery = true } label: {
                Label(featureText("Clip", "Clip"), systemImage: "plus").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, RVSpacing.m).frame(height: 32)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }
            .disabled(voiceActive)
            .accessibilityLabel(featureText("Video aus der Galerie anhängen", "Append a video from your gallery"))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, RVSpacing.l)
        .disabled(busy)
    }

    // MARK: Werkzeuge

    private var selectedClip: TimelineClip? {
        guard case .clip(let id) = selection else { return nil }
        return model.project.clips.first { $0.id == id }
    }

    private var selectedOverlay: CreateOverlay? {
        guard case .overlay(let id) = selection else { return nil }
        return model.project.overlays.first { $0.id == id }
    }

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                if voiceActive {
                    StudioTool(icon: "stop.circle.fill", title: featureText("Stopp", "Stop"), tint: AppColor.heart) { model.stopVoice() }
                } else if let clip = selectedClip {
                    clipTools(clip)
                } else if let overlay = selectedOverlay {
                    overlayTools(overlay)
                } else {
                    mainTools
                }
            }
            .padding(.horizontal, RVSpacing.s)
        }
        .frame(height: 64)
        .background(Color.white.opacity(0.07))
        .disabled(busy)
    }

    @ViewBuilder private var mainTools: some View {
        if model.isVideo {
            splitTool
        }
        StudioTool(icon: "textformat", title: "Text") { model.pause(); textEdit = TextDraft() }
        StudioTool(icon: "face.smiling", title: "Sticker") { model.pause(); showStickers = true }
        StudioTool(icon: "camera.filters", title: featureText("Filter", "Filter"), active: model.project.filter != .none) { toggle(.filter) }
        if model.isVideo {
            StudioTool(icon: "slider.horizontal.3", title: featureText("Ton", "Audio")) { showMix = true }
            StudioTool(icon: "mic.fill", title: model.project.voiceURL == nil ? featureText("Stimme", "Voice") : featureText("Neu sprechen", "Redo voice"),
                       active: model.project.voiceURL != nil) {
                Task { if let error = await model.startVoice() { message = error } }
            }
            if model.project.voiceURL != nil {
                StudioTool(icon: "mic.slash", title: featureText("Stimme löschen", "Delete voice")) { model.deleteVoice() }
            }
            if model.project.hasTempo {
                StudioTool(icon: "speedometer", title: featureText("Tempo-Sticker", "Speed sticker")) { model.pause(); showTempoStyles = true }
            }
        }
    }

    private var splitTool: some View {
        StudioTool(icon: "scissors", title: featureText("Teilen", "Split")) {
            model.pause()
            let time = model.clock.time
            guard model.project.canSplit(at: time) else {
                message = featureText("Schiebe den weißen Strich an die Stelle, an der du teilen willst.", "Move the white line to where you want to split.")
                return
            }
            var tail: UUID?
            model.change { tail = $0.split(at: time) }
            if let tail { selection = .clip(tail) }
            RVHaptic.light()
        }
    }

    @ViewBuilder private func clipTools(_ clip: TimelineClip) -> some View {
        let index = model.project.clips.firstIndex { $0.id == clip.id } ?? 0
        StudioTool(icon: "chevron.down", title: featureText("Fertig", "Done")) { selection = nil }
        splitTool
        StudioTool(icon: "speedometer", title: StudioTime.speed(clip.speed), active: clip.speed != 1) { toggle(.speed) }
        StudioTool(icon: "arrow.left.to.line", title: featureText("Nach vorn", "Earlier"), enabled: index > 0) { move(clip.id, by: -1) }
        StudioTool(icon: "arrow.right.to.line", title: featureText("Nach hinten", "Later"), enabled: index + 1 < model.project.clips.count) { move(clip.id, by: 1) }
        StudioTool(icon: "plus.square.on.square", title: featureText("Verdoppeln", "Duplicate")) { model.change { $0.duplicate(clip.id) } }
        StudioTool(icon: "trash", title: featureText("Löschen", "Delete"), enabled: model.project.clips.count > 1, tint: AppColor.heart) {
            model.change { $0.remove(clip.id) }
            selection = nil
        }
    }

    @ViewBuilder private func overlayTools(_ overlay: CreateOverlay) -> some View {
        StudioTool(icon: "chevron.down", title: featureText("Fertig", "Done")) { selection = nil }
        if overlay.preview == nil {
            StudioTool(icon: "pencil", title: featureText("Ändern", "Edit")) { edit(overlay) }
        }
        if model.isVideo {
            StudioTool(icon: "arrow.right.to.line.compact", title: featureText("Ab hier", "From here")) { setRange(overlay.id, start: model.clock.time) }
            StudioTool(icon: "arrow.left.to.line.compact", title: featureText("Bis hier", "Until here")) { setRange(overlay.id, end: model.clock.time) }
            StudioTool(icon: "arrow.left.and.right", title: featureText("Ganzes Video", "Whole video")) {
                changeOverlay(overlay.id) { $0.start = 0; $0.end = nil }
            }
        }
        StudioTool(icon: "trash", title: featureText("Löschen", "Delete"), tint: AppColor.heart) {
            model.change { $0.overlays.removeAll { $0.id == overlay.id } }
            selection = nil
        }
    }

    private func toggle(_ value: Panel) {
        withAnimation(.easeOut(duration: 0.18)) { panel = panel == value ? nil : value }
    }

    private func move(_ id: UUID, by offset: Int) {
        model.change { $0.move(id, by: offset) }
        model.seek(to: model.project.startTime(of: id) + 0.01)
    }

    private func setRange(_ id: UUID, start: Double? = nil, end: Double? = nil) {
        changeOverlay(id) { overlay in
            if let start {
                overlay.start = start
                if let last = overlay.end, last < start + ClipProject.minimumOverlay { overlay.end = nil }
            }
            if let end, end >= overlay.start + ClipProject.minimumOverlay { overlay.end = end }
        }
    }

    private func changeOverlay(_ id: UUID, _ edit: (inout CreateOverlay) -> Void) {
        model.change { project in
            guard let index = project.overlays.firstIndex(where: { $0.id == id }) else { return }
            edit(&project.overlays[index])
            project.fitToDuration()
        }
    }

    private func removeTempo() {
        model.change { project in for index in project.clips.indices { project.clips[index].samples = [] } }
    }

    // MARK: Filter und Tempo

    @ViewBuilder private func panelView(_ panel: Panel) -> some View {
        VStack(spacing: RVSpacing.xs) {
            switch panel {
            case .filter:
                chips(VideoFilter.allCases, title: \.title, isSelected: { $0 == model.project.filter }) { item in model.change { $0.filter = item } }
                if model.project.filter != .none {
                    Slider(value: Binding(get: { model.project.filterStrength }, set: { value in model.adjust { $0.filterStrength = value } }), in: 0.1...1) { editing in
                        if !editing { model.endAdjusting() }
                    }
                    .tint(AppColor.pulse).padding(.horizontal, RVSpacing.l)
                    .accessibilityLabel(featureText("Stärke des Filters", "Filter strength"))
                }
            case .speed:
                if let clip = selectedClip {
                    chips(ClipProject.speeds.map { SpeedChoice(value: $0) }, title: \.title, isSelected: { $0.value == clip.speed }) { item in
                        model.change { $0.setSpeed(item.value, for: clip.id) }
                    }
                }
            }
        }
        .padding(.vertical, RVSpacing.s)
        .background(Color.white.opacity(0.07))
        .disabled(busy)
    }

    private struct SpeedChoice: Identifiable {
        let value: Double
        var id: Double { value }
        var title: String { StudioTime.speed(value) }
    }

    private func chips<Item: Identifiable>(_ items: [Item], title: @escaping (Item) -> String, isSelected: @escaping (Item) -> Bool,
                                           action: @escaping (Item) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(items) { item in
                    RidiverseChip(title: title(item), isSelected: isSelected(item), large: true) { action(item); RVHaptic.light() }
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    private var mixSheet: some View {
        AudioMixSheet(micVolume: volume(\.micLevel, fallback: model.micVolume), soundVolume: volume(\.soundVolume), voiceVolume: volume(\.voiceVolume),
                      hasOriginal: model.hasOriginalAudio, hasSound: model.sound != nil, hasVoice: model.project.voiceURL != nil)
    }

    private func volume(_ path: WritableKeyPath<ClipProject, Double>) -> Binding<Double> {
        Binding(get: { model.project[keyPath: path] }, set: { value in model.adjust(pausing: false) { $0[keyPath: path] = value } })
    }

    private func volume(_ path: WritableKeyPath<ClipProject, Double?>, fallback: Double) -> Binding<Double> {
        Binding(get: { model.project[keyPath: path] ?? fallback }, set: { value in model.adjust(pausing: false) { $0[keyPath: path] = value } })
    }

    // MARK: Texte, Sticker, Foto

    private func edit(_ overlay: CreateOverlay) {
        model.pause()
        textEdit = TextDraft(overlayId: overlay.id, text: overlay.text, color: overlay.color, boxed: overlay.boxed)
    }

    private func apply(_ draft: TextDraft) {
        if let id = draft.overlayId {
            changeOverlay(id) { $0.text = draft.text; $0.color = draft.color; $0.boxed = draft.boxed }
            return
        }
        var overlay = CreateOverlay.label(draft.text)
        overlay.color = draft.color
        overlay.boxed = draft.boxed
        model.change { $0.overlays.append(overlay) }
        selection = .overlay(overlay.id)
    }

    /// Lädt den Sticker einmal vollständig; ins Video kommt er beim Fertigstellen.
    @MainActor private func addSticker(_ id: String) async {
        loadingSticker = true
        defer { loadingSticker = false }
        do {
            let address = try await StickerLibraryRepository.shared.media(id)
            guard let url = URL(string: address) else { throw URLError(.badURL) }
            let data = try await StickerLibraryRepository.download(url, maxBytes: 5_000_000)
            guard let overlay = CreateOverlay.sticker(data) else { throw URLError(.cannotDecodeContentData) }
            model.change { $0.overlays.append(overlay) }
            selection = .overlay(overlay.id)
        } catch {
            message = featureText("Der Sticker konnte nicht geladen werden.", "The sticker could not be loaded.")
        }
    }

    private struct PhotoLook: Equatable {
        let photo: Data?
        let filter: VideoFilter
        let strength: Double
    }

    private var photoLook: PhotoLook { PhotoLook(photo: model.photo, filter: model.project.filter, strength: model.project.filterStrength) }

    @MainActor private func updatePhoto() async {
        guard let data = model.photo else { return }
        if photoPreview == nil { photoPreview = UIImage(data: data) }
        let look = photoLook
        // Beim Ziehen am Regler nur den letzten Stand rechnen.
        do { try await Task.sleep(nanoseconds: 60_000_000) } catch { return }
        let image = await Task.detached(priority: .userInitiated) {
            UIImage(data: OverlayRenderer.photo(data, overlays: [], filter: look.filter, strength: look.strength) ?? data)
        }.value
        if !Task.isCancelled { photoPreview = image }
    }

    // MARK: Fertigstellen

    private var canStory: Bool {
        !model.isVideo || (model.duration > 0 && model.duration <= StoryVideoExport.maxSeconds + 0.5)
    }

    private var finishBar: some View {
        HStack(spacing: RVSpacing.m) {
            if canStory {
                Button { start { await publishStory() } } label: {
                    Text(featureText("Deine Story", "Your story")).font(.headline).foregroundColor(.black)
                        .frame(maxWidth: .infinity).frame(height: 48).background(Color.white, in: Capsule())
                }
            }
            Button { start { await finish() } } label: {
                Text(featureText("Weiter", "Next")).font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity).frame(height: 48).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .disabled(busy || voiceActive || (model.isVideo && model.duration <= 0))
        .opacity(busy ? 0.5 : 1)
    }

    private func workView(_ work: Work) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: RVSpacing.m) {
                if let progress = work.progress {
                    ProgressView(value: progress).tint(AppColor.pulse).frame(width: 180)
                    Text(work.title + " \(Int(progress * 100)) %").font(.subheadline.weight(.semibold).monospacedDigit())
                    Button(featureText("Abbrechen", "Cancel")) { workTask?.cancel() }.font(.subheadline).frame(minHeight: 44)
                } else {
                    ProgressView().tint(.white).scaleEffect(1.2)
                    Text(work.title).font(.subheadline.weight(.semibold))
                }
            }
            .padding(RVSpacing.xl)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
        .foregroundColor(.white)
    }

    private func start(_ action: @escaping @MainActor () async -> Void) {
        guard work == nil else { return }
        selection = nil
        panel = nil
        RVHaptic.light()
        work = Work(title: featureText("Wird erstellt …", "Rendering …"), progress: model.isVideo ? 0 : nil)
        workTask = Task { @MainActor in
            await action()
            work = nil
        }
    }

    @MainActor private func render() async -> UploadPreset? {
        do {
            return try await model.render { value in if work?.progress != nil { work?.progress = value } }
        } catch is CancellationError {
            return nil
        } catch {
            if !Task.isCancelled { message = renderMessage(for: error) }
            return nil
        }
    }

    private func renderMessage(for error: Error) -> String {
        switch MediaProblem(error) {
        case .storage:
            return featureText("Dein iPhone hat zu wenig freien Speicher für dieses Video. Mach etwas Platz und tippe noch einmal. Deine Bearbeitung bleibt hier offen.",
                               "Your iPhone does not have enough free storage for this video. Free up some space and tap again. Your edit stays open here.")
        case .interrupted:
            return featureText("Das Erstellen wurde unterbrochen, zum Beispiel durch einen Anruf oder weil die App im Hintergrund war. Deine Bearbeitung ist noch da. Tippe einfach noch einmal.",
                               "Rendering was interrupted, for example by a call or because the app was in the background. Your edit is still here. Just tap again.")
        case .cloud, .other:
            return featureText("Die Bearbeitung konnte nicht gespeichert werden. Deine Bearbeitung ist noch da. Tippe noch einmal.",
                               "Your edit could not be saved. Your edit is still here. Tap again.")
        }
    }

    @MainActor private func finish() async {
        if let result = await render() { onNext(result) }
    }

    @MainActor private func publishStory() async {
        guard let uid = Auth.auth().currentUser?.uid, let result = await render() else { return }
        work = Work(title: featureText("Story wird hochgeladen …", "Uploading story …"), progress: nil)
        do {
            switch result {
            case .image(let data):
                try await StoryRepository().publish(data, expectedUid: uid)
            case .video(let url):
                defer { try? FileManager.default.removeItem(at: url) }
                let small = try await StoryVideoExport.video(from: url, start: 0)
                defer { try? FileManager.default.removeItem(at: small) }
                let poster = try await StoryVideoExport.poster(of: small)
                try await StoryRepository().publishVideo(try Data(contentsOf: small), poster: poster, expectedUid: uid)
            case .text:
                return
            }
            RVHaptic.success()
            onStoryDone()
        } catch {
            message = storyMessage(for: error)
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

/// Aktuelle Stelle und Gesamtlänge.
private struct StudioTimeLabel: View {
    @ObservedObject var clock: StudioClock
    let total: Double
    let tooLong: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(StudioTime.exact(clock.time) + " / " + StudioTime.exact(total)).font(.caption.weight(.semibold).monospacedDigit())
            if tooLong { Text(featureText("Zu lang, bitte kürzen", "Too long, please trim")).font(.caption2).foregroundColor(AppColor.signal) }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Ein Werkzeug in der unteren Leiste.
struct StudioTool: View {
    let icon: String
    let title: String
    var active = false
    var enabled = true
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(height: 24)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundColor(tint ?? (active ? AppColor.pulse : .white))
            .frame(width: 70, height: 60)
            .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(title)
    }
}

/// Videovorschau ohne Bedienelemente; nutzt dieselbe Ebene wie der Feed.
private struct StudioPlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.avLayer.player = player
        view.avLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {}
}
