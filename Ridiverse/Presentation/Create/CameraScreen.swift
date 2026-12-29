import SwiftUI
import AVFoundation
import UIKit

/// Aufnahmeart unten in der Kamera.
enum CaptureMode: Hashable {
    case video(Int)
    case photo
    case text
}

/// Erstellen-Kamera: mehrere Abschnitte hintereinander, Antippen stellt scharf (mit weichem Hintergrund, wo das iPhone es kann).
struct CameraScreen: View {
    let isPlus: Bool
    let user: User
    let hasDraft: Bool
    @Binding var sound: ChosenSound?
    /// Schon aufgenommene Abschnitte; gehören dem Ablauf, damit sie beim Wechsel in die Bearbeitung bleiben.
    @Binding var clips: [RecordedClip]
    let onClose: () -> Void
    let onDone: () -> Void
    let onPhoto: (Data) -> Void
    let onGallery: () -> Void
    let onText: () -> Void
    let onDraft: () -> Void

    @StateObject private var camera = CameraEngine()
    @StateObject private var tracker = RideStickerTracker()
    @ObservedObject private var tempoLook = RideStickerLook.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("rideverse.camera.grid") private var grid = false
    /// Antippen macht den Hintergrund weich; über „Unschärfe“ abschaltbar.
    @AppStorage("rideverse.camera.blur") private var autoBlur = true
    @State private var link = CameraPreviewLink()
    @State private var mode: CaptureMode = .video(30)
    @State private var delay = 0
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var pinchBase: CGFloat?
    @State private var focusPoint: CGPoint?
    @State private var focusId = 0
    @State private var pendingFocus = false
    @State private var exposureBase: Float?
    @State private var stickerOn = false
    @State private var showStickerNotice = false
    @State private var showStickerStyles = false
    @State private var askRemoveTempo = false
    @State private var showSounds = false
    @State private var showLongInfo = false
    @State private var askDelete = false
    @State private var askClose = false
    @State private var message: String?
    @State private var blurRetry = false
    @State private var draftThumbnail: UIImage?

    private var recorded: Double { clips.reduce(0) { $0 + $1.duration } }
    private var maxSeconds: Double { if case .video(let seconds) = mode { return Double(seconds) }; return 0 }

    private var modes: [(CaptureMode, String)] {
        [(.video(ShortVideo.plusMaxDurationSeconds), featureText("2 Min.", "2 min")),
         (.video(ShortVideo.freeMaxDurationSeconds), featureText("30 Sek.", "30 s")),
         (.video(15), featureText("15 Sek.", "15 s")),
         (.photo, featureText("Foto", "Photo")),
         (.text, "Text")]
    }

    var body: some View {
        layout
            .sheet(isPresented: $showSounds, onDismiss: { camera.configureAudio(withSound: sound != nil) }) {
                VideoSoundPicker { url, title, videoId, uid, username in
                    sound = ChosenSound(url: url, title: title, videoId: videoId, uid: uid, username: username)
                }
            }
            .sheet(isPresented: $showStickerStyles) {
                RideStickerSheet(active: stickerOn, onPick: { stickerOn = true; tracker.start() }, onOff: { stickerOn = false; tracker.stop() })
            }
            .sheet(isPresented: $showLongInfo) {
                NavigationStack {
                    CreatorAccessView(user: user)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { showLongInfo = false } } }
                }
                .presentationDetents([.medium])
            }
            .confirmationDialog(featureText("Tempo-Sticker", "Speed sticker"), isPresented: $askRemoveTempo, titleVisibility: .visible) {
                Button(featureText("Sticker löschen", "Delete sticker"), role: .destructive) { stickerOn = false; tracker.stop() }
                Button(featureText("Anderes Design", "Change style")) { showStickerStyles = true }
            }
            .confirmationDialog(featureText("Letzten Abschnitt löschen?", "Delete the last clip?"), isPresented: $askDelete, titleVisibility: .visible) {
                Button(featureText("Löschen", "Delete"), role: .destructive) { if !clips.isEmpty { clips.removeLast() } }
            }
            .confirmationDialog(featureText("Aufnahme verwerfen?", "Discard recording?"), isPresented: $askClose, titleVisibility: .visible) {
                Button(featureText("Verwerfen", "Discard"), role: .destructive, action: onClose)
            }
            .alert(featureText("Tempo im Video", "Speed in your video"), isPresented: $showStickerNotice) {
                Button(featureText("Verstanden", "Got it")) { showStickerStyles = true }
                Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
            } message: {
                Text(featureText("Halte dich an die Verkehrsregeln und bediene das Handy nicht während der Fahrt.", "Obey traffic laws and do not operate your phone while riding."))
            }
            .alert(featureText("Kamera", "Camera"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
    }

    private var layout: some View {
        VStack(spacing: 0) {
            ZStack {
                if camera.denied { deniedView } else { viewfinder }
                controls
                if countdown > 0 {
                    Text("\(countdown)").font(.system(size: 96, weight: .black)).shadow(radius: 10)
                        .id(countdown)
                        .transition(.scale(scale: 1.6).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeOut(duration: 0.25), value: countdown)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
            bottom
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task { await loadDraftThumbnail() }
        .task { await begin() }
        .onDisappear { countdownTask?.cancel(); camera.stop(); tracker.stop() }
        .onChange(of: scenePhase) { phase in 
            if phase == .background { countdownTask?.cancel(); countdown = 0; camera.stopRecording() }
            if phase == .active { camera.resume() }
        }
        .onChange(of: showSounds) { open in if open { camera.releaseMicrophone() } }
        .onChange(of: sound) { value in if !showSounds { camera.configureAudio(withSound: value != nil) } }
        .onChange(of: camera.switching) { busy in
            if !busy && blurRetry { blurRetry = false; if !camera.blurOn { message = blurProblem } }
            if busy { if !pendingFocus { focusPoint = nil } } else if pendingFocus { Task { await focusAfterSwitch() } }
        }
    }

    private func begin() async {
        camera.onRecordingStarted = {
            if stickerOn { tracker.beginRecording(continuing: !clips.isEmpty) }
            camera.playMusic()
        }
        camera.onClip = { url in
            tracker.endRecording()
            let samples = stickerOn ? tracker.samples : []
            Task { await add(url, samples: samples) }
        }
        camera.onPhoto = onPhoto
        camera.onFailure = { failure in
            tracker.endRecording()
            message = text(for: failure)
        }
        await camera.start(withSound: sound != nil)
    }

    private func text(for failure: CameraEngine.Failure) -> String {
        switch failure {
        case .storageFull:
            return featureText("Dein Speicher ist voll. Mach etwas Platz und versuche es noch einmal.", "Your storage is full. Free up some space and try again.")
        case .stopped:
            return featureText("Die Kamera wurde unterbrochen. Schließe sie und öffne sie noch einmal.", "The camera was interrupted. Close it and open it again.")
        case .other(let code):
            let detail = code.map { " (\($0))" } ?? ""
            return featureText("Die Aufnahme hat nicht geklappt. Versuche es noch einmal.", "The recording failed. Please try again.") + detail
        }
    }

    @MainActor private func add(_ url: URL, samples: [RideStickerSample]) async {
        guard let seconds = try? await AVURLAsset(url: url).load(.duration).seconds, seconds.isFinite, seconds >= ClipProject.minimumClip else { return }
        clips.append(RecordedClip(url: url, duration: seconds, samples: samples))
        // Zeit voll: direkt weiter zur Bearbeitung.
        if maxSeconds > 0, recorded >= maxSeconds - 0.4 { onDone() }
    }

    // MARK: Sucher

    private var viewfinder: some View {
        ZStack(alignment: .topLeading) {
            CameraPreview(session: camera.session, link: link)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { camera.flip() }
                .onTapGesture { point in focus(at: point) }
                .gesture(brightness)
                .simultaneousGesture(pinch)
            if grid { gridLines }
            if camera.blurOn { SubjectFrame(subjects: camera.subjects, link: link) }
            if let focusPoint {
                FocusMark(exposure: camera.exposure).id(focusId).position(focusPoint)
            }
            if stickerOn && !tracker.denied { tempoBadge }
            if camera.switching {
                Color.black.opacity(0.35).allowsHitTesting(false)
            }
        }
    }

    private func focus(at point: CGPoint) {
        guard !camera.switching else { return }
        focusPoint = point
        focusId += 1
        RVHaptic.light()
        if autoBlur && camera.blurState == .ready && !camera.blurOn && !camera.isRecording {
            // Der Wechsel in die Unschärfe baut die Kamera kurz um; danach wird auf dieselbe Stelle scharf gestellt.
            pendingFocus = true
            camera.setBlur(true)
        } else {
            applyFocus()
        }
        hideFocusLater()
    }

    private func applyFocus() {
        guard let focusPoint, let points = link.points(at: focusPoint) else { return }
        camera.focus(device: points.device, metadata: points.metadata)
    }

    @MainActor private func focusAfterSwitch() async {
        // Erst wenn wieder Bilder laufen, findet die Kamera das Objekt.
        try? await Task.sleep(nanoseconds: 450_000_000)
        pendingFocus = false
        applyFocus()
    }

    private func hideFocusLater() {
        let shown = focusId
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if focusId == shown && exposureBase == nil { focusPoint = nil }
        }
    }

    /// Nach dem Antippen: hoch wischen macht heller, runter dunkler.
    private var brightness: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard focusPoint != nil, pinchBase == nil else { return }
                if exposureBase == nil { exposureBase = camera.exposure }
                camera.setExposure((exposureBase ?? 0) - Float(value.translation.height) / 110)
            }
            .onEnded { _ in
                exposureBase = nil
                if focusPoint != nil { hideFocusLater() }
            }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchBase == nil { pinchBase = camera.zoom }
                camera.setZoom((pinchBase ?? 1) * value)
            }
            .onEnded { _ in pinchBase = nil }
    }

    private var tempoBadge: some View {
        GeometryReader { geo in
            RideStickerBadge(sample: tracker.current)
                .contentShape(Rectangle())
                .onTapGesture { if !camera.isRecording { askRemoveTempo = true } }
                .gesture(DragGesture(coordinateSpace: .named("tempoCamera")).onChanged { value in
                    tempoLook.position = CGPoint(x: min(1, max(0, value.location.x / max(1, geo.size.width))),
                                                 y: min(1, max(0, value.location.y / max(1, geo.size.height))))
                })
                .position(x: geo.size.width * tempoLook.position.x, y: geo.size.height * tempoLook.position.y)
        }
        .coordinateSpace(name: "tempoCamera")
    }

    private var gridLines: some View {
        GeometryReader { proxy in
            Path { path in
                for part in 1...2 {
                    let x = proxy.size.width * CGFloat(part) / 3
                    let y = proxy.size.height * CGFloat(part) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.35), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }

    private var deniedView: some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text(featureText("Erlaube die Kamera in den Einstellungen, um aufzunehmen.", "Allow camera access in Settings to record."))
                .font(.subheadline).multilineTextAlignment(.center)
            Button(featureText("Einstellungen öffnen", "Open Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.headline).foregroundColor(AppColor.accent)
        }
        .padding(RVSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Bedienung über dem Bild

    private var controls: some View {
        VStack(spacing: RVSpacing.m) {
            if maxSeconds > 0 && (camera.isRecording || !clips.isEmpty) { progress }
            if !camera.isRecording {
                HStack {
                    Button { if clips.isEmpty { onClose() } else { askClose = true } } label: {
                        Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(featureText("Schließen", "Close"))
                    Spacer(minLength: 0)
                    SoundPill(title: sound?.title, onPick: { showSounds = true }, onRemove: { sound = nil })
                    Spacer(minLength: 0)
                    Button { camera.flip() } label: {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.title3.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(featureText("Kamera wechseln", "Switch camera"))
                }
                .shadow(color: .black.opacity(0.4), radius: 3)
                HStack {
                    Spacer()
                    tools
                }
            }
            Spacer()
            if !camera.isRecording { hint }
            if !camera.denied && camera.lenses.count > 1 { lensBar }
        }
        .padding(RVSpacing.m)
    }

    private var tools: some View {
        VStack(spacing: 0) {
            CameraTool(icon: "camera.aperture", title: featureText("Unschärfe", "Blur"), active: camera.blurOn) { toggleBlur() }
            if camera.hasTorch {
                CameraTool(icon: camera.torchOn ? "bolt.fill" : "bolt.slash", title: featureText("Licht", "Light"), active: camera.torchOn) { camera.toggleTorch() }
            }
            CameraTool(icon: "timer", title: delay == 0 ? "Timer" : "\(delay) s", active: delay > 0) { delay = delay == 0 ? 3 : delay == 3 ? 10 : 0 }
            CameraTool(icon: "speedometer", title: featureText("Tempo", "Speed"), active: stickerOn) {
                if stickerOn { showStickerStyles = true } else { showStickerNotice = true }
            }
            CameraTool(icon: "squareshape.split.3x3", title: featureText("Raster", "Grid"), active: grid) { grid.toggle() }
        }
        .padding(.vertical, RVSpacing.xs)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func toggleBlur() {
        guard !camera.isRecording else {
            message = featureText("Während der Aufnahme lässt sich die Unschärfe nicht umschalten.", "Blur cannot be switched while recording.")
            return
        }
        switch camera.blurState {
        case .starting: message = featureText("Die Kamera startet noch. Gleich noch einmal antippen.", "The camera is still starting. Tap again in a moment.")
        case .ready:
            autoBlur = !camera.blurOn
            blurRetry = autoBlur
            camera.setBlur(!camera.blurOn)
        case .failed:
            // Neuer Versuch; klappt er nicht, erklärt `blurProblem`, woran es liegt.
            autoBlur = true
            blurRetry = true
            camera.setBlur(true)
        case .otherSide: message = featureText("Auf dieser Seite bietet dein iPhone die Unschärfe nicht an. Dreh die Kamera um, dort geht sie.", "Your iPhone does not offer blur on this side. Flip the camera, it works there.")
        case .needsUpdate: message = featureText("Die Unschärfe braucht iOS 26 oder neuer. Antippen stellt trotzdem scharf.", "Blur needs iOS 26 or newer. Tapping still sets the focus.")
        case .unsupported: message = blurProblem
        }
    }

    /// Mit den Angaben von iOS, damit sich die Ursache an einem Foto dieses Hinweises erkennen lässt.
    private var blurProblem: String {
        featureText("iOS stellt der App die Unschärfe gerade nicht bereit. Aufnehmen geht normal weiter.\n\nMach bitte ein Foto von diesem Hinweis:\n",
                    "iOS is not providing blur to the app right now. Recording works as usual.\n\nPlease take a screenshot of this note:\n") + camera.blurInfo
    }

    @ViewBuilder private var hint: some View {
        if stickerOn && tracker.denied {
            hintText(featureText("Ohne Standortberechtigung kein Tempo.", "No speed without location access."))
        } else if sound != nil {
            hintText(featureText("Mit Musik ist das Mikrofon aus. Einsprechen geht danach.", "The microphone is off with music. You can add your voice afterwards."))
        } else if camera.blurOn && focusPoint == nil {
            hintLabel(SubjectHint(subjects: camera.subjects))
        }
    }

    private func hintText(_ text: String) -> some View { hintLabel(Text(text)) }

    private func hintLabel(_ label: some View) -> some View {
        label.font(.caption.weight(.semibold)).multilineTextAlignment(.center)
            .padding(.horizontal, RVSpacing.m).padding(.vertical, 6)
            .background(Color.black.opacity(0.45), in: Capsule())
            .allowsHitTesting(false)
    }

    /// Ein Strich je Abschnitt und die verbleibende Zeit.
    private var progress: some View {
        let running = camera.isRecording ? camera.elapsed : 0
        let total = min(maxSeconds, recorded + running)
        return VStack(spacing: RVSpacing.s) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.3))
                    Capsule().fill(AppColor.pulse).frame(width: proxy.size.width * CGFloat(total / max(1, maxSeconds)))
                    ForEach(marks, id: \.self) { mark in
                        Rectangle().fill(Color.black).frame(width: 2).offset(x: proxy.size.width * CGFloat(mark / max(1, maxSeconds)) - 1)
                    }
                }
            }
            .frame(height: 5)
            HStack(spacing: 6) {
                if camera.isRecording { Circle().fill(AppColor.signal).frame(width: 8, height: 8) }
                Text(StudioTime.exact(total) + " / " + StudioTime.short(maxSeconds)).font(.caption.weight(.bold).monospacedDigit())
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, 4)
            .background(Color.black.opacity(0.45), in: Capsule())
        }
    }

    private var marks: [Double] {
        var sum = 0.0
        return clips.map { sum += $0.duration; return sum }
    }

    private var lensBar: some View {
        let current = camera.lenses.last { $0 <= camera.zoom + 0.01 } ?? camera.lenses[0]
        return HStack(spacing: RVSpacing.xs) {
            ForEach(camera.lenses, id: \.self) { lens in
                let active = lens == current
                Button { camera.setZoom(lens, smooth: true); RVHaptic.light() } label: {
                    Text(active ? zoomText(camera.zoom) + "×" : zoomText(lens))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundColor(active ? AppColor.pulse : .white)
                        .frame(width: active ? 42 : 34, height: active ? 42 : 34)
                        .background(Color.black.opacity(active ? 0.6 : 0.35), in: Circle())
                }
                .accessibilityLabel(zoomText(lens) + "×")
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.25), in: Capsule())
    }

    private func zoomText(_ value: CGFloat) -> String {
        let rounded = (Double(value) * 10).rounded() / 10
        let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        return featureText(text.replacingOccurrences(of: ".", with: ","), text)
    }

    // MARK: Unten

    private var bottom: some View {
        VStack(spacing: RVSpacing.m) {
            HStack {
                leftButton.frame(width: 84)
                Spacer(minLength: 0)
                shutter
                Spacer(minLength: 0)
                rightButton.frame(width: 84)
            }
            modeBar
                .opacity(camera.isRecording ? 0 : 1)
                .disabled(camera.isRecording)
        }
        .padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.m).padding(.bottom, RVSpacing.s)
    }

    @ViewBuilder private var leftButton: some View {
        if camera.isRecording {
            Color.clear.frame(height: 44)
        } else if clips.isEmpty {
            sideButton(featureText("Galerie", "Gallery"), action: onGallery) { Image(systemName: "photo.on.rectangle").font(.title2) }
        } else {
            sideButton(featureText("Löschen", "Delete"), action: { askDelete = true }) { Image(systemName: "delete.left").font(.title2) }
        }
    }

    @ViewBuilder private var rightButton: some View {
        if camera.isRecording {
            Color.clear.frame(height: 44)
        } else if !clips.isEmpty {
            Button(action: onDone) {
                Image(systemName: "checkmark").font(.title3.weight(.bold)).foregroundColor(AppColor.onBrand)
                    .frame(width: 52, height: 52).background(AppColor.pulse, in: Circle())
            }
            .accessibilityLabel(featureText("Weiter zur Bearbeitung", "Continue to editing"))
        } else if hasDraft {
            sideButton(featureText("Entwurf", "Draft"), action: onDraft) {
                if let draftThumbnail {
                    Image(uiImage: draftThumbnail).resizable().scaledToFill().frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous)).allowsHitTesting(false)
                } else {
                    Image(systemName: "tray.full").font(.title2)
                }
            }
        }
    }

    private func sideButton<Icon: View>(_ title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon().frame(height: 30)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1)
            }
            .frame(width: 84, height: 54)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    private var shutter: some View {
        Button(action: shutterTapped) {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 78, height: 78)
                RoundedRectangle(cornerRadius: camera.isRecording ? 8 : 32, style: .continuous)
                    .fill(mode == .photo ? Color.white : AppColor.signal)
                    .frame(width: camera.isRecording ? 32 : 64, height: camera.isRecording ? 32 : 64)
            }
            .animation(.easeOut(duration: 0.18), value: camera.isRecording)
            .contentShape(Circle())
        }
        .buttonStyle(RVPressStyle())
        .disabled(camera.denied || camera.switching)
        .accessibilityLabel(camera.isRecording ? featureText("Aufnahme stoppen", "Stop recording") : featureText("Aufnehmen", "Record"))
    }

    private var modeBar: some View {
        HStack(spacing: RVSpacing.xs) {
            ForEach(modes, id: \.0) { item in
                Button { select(item.0) } label: {
                    Text(item.1).font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundColor(mode == item.0 ? .black : .white)
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(mode == item.0 ? Color.white : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                // Mit begonnener Aufnahme nur Längen, in die sie noch passt.
                .disabled(!canSelect(item.0))
                .opacity(canSelect(item.0) ? 1 : 0.35)
            }
        }
    }

    private func canSelect(_ value: CaptureMode) -> Bool {
        guard !clips.isEmpty else { return true }
        if case .video(let seconds) = value { return Double(seconds) > recorded }
        return false
    }

    private func select(_ value: CaptureMode) {
        RVHaptic.light()
        if value == .text { onText() }
        else if value == .video(ShortVideo.plusMaxDurationSeconds) && !isPlus { showLongInfo = true }
        else { mode = value }
    }

    // MARK: Auslösen

    private func shutterTapped() {
        RVHaptic.light()
        if camera.isRecording { camera.stopRecording(); return }
        // Zweites Antippen bricht den Countdown ab.
        if countdown > 0 { countdownTask?.cancel(); countdown = 0; return }
        countdownTask?.cancel()
        countdownTask = Task { @MainActor in
            var remaining = delay
            while remaining > 0 {
                countdown = remaining
                RVHaptic.light()
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                remaining -= 1
            }
            countdown = 0
            capture()
        }
    }

    private func capture() {
        if mode == .photo { camera.takePhoto(); return }
        let rest = maxSeconds - recorded
        guard rest > 0.4 else { onDone(); return }
        camera.prepareMusic(sound?.url, at: recorded)
        camera.startRecording(maxSeconds: rest)
    }

    @MainActor private func loadDraftThumbnail() async {
        guard hasDraft else { return }
        if let url = ComposerDraft.video(user.uid) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 160, height: 160)
            if let picture = try? await generator.image(at: .zero).image { draftThumbnail = UIImage(cgImage: picture) }
        } else if let data = ComposerDraft.image(user.uid) {
            draftThumbnail = UIImage(data: data)
        }
    }
}

/// „Sound hinzufügen“-Pille oben in Kamera und Bearbeitung.
struct SoundPill: View {
    let title: String?
    let onPick: () -> Void
    let onRemove: () -> Void

    var body: some View {
        // Die Abstände gehören zu den Knöpfen, damit die ganze Pille reagiert.
        HStack(spacing: 0) {
            Button(action: onPick) {
                Label(title ?? featureText("Sound", "Sound"), systemImage: "music.note")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                    .padding(.leading, RVSpacing.l).padding(.trailing, title == nil ? RVSpacing.l : RVSpacing.xs)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(title ?? featureText("Sound hinzufügen", "Add sound"))
            if title != nil {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel(featureText("Sound entfernen", "Remove sound"))
            }
        }
        .foregroundColor(.white)
        .frame(maxWidth: 200)
        .background(Color.white.opacity(0.16), in: Capsule())
        .background(Color.black.opacity(0.35), in: Capsule())
    }
}

/// Ein Werkzeug in der rechten Leiste der Kamera.
private struct CameraTool: View {
    let icon: String
    let title: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button { action(); RVHaptic.light() } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundColor(active ? AppColor.pulse : .white)
            .frame(width: 58, height: 50)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}
