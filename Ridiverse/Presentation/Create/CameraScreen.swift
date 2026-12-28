import SwiftUI
import AVFoundation
import UIKit

/// Aufnahmeart unten in der Kamera.
enum CaptureMode: Hashable {
    case video(Int)
    case photo
    case text
}

/// Erstellen-Kamera wie bei TikTok: Sound oben, Werkzeuge rechts, Dauer/Art über dem Auslöser, Galerie unten links.
struct CameraScreen: View {
    let isPlus: Bool
    let user: User
    let hasDraft: Bool
    @Binding var soundURL: URL?
    @Binding var soundTitle: String
    @Binding var soundSourceVideoId: String?
    @Binding var soundSourceUid: String?
    @Binding var soundSourceUsername: String?
    let onClose: () -> Void
    let onVideo: (URL, [RideStickerSample]) -> Void
    let onPhoto: (Data) -> Void
    let onGallery: () -> Void
    let onText: () -> Void
    let onDraft: () -> Void

    @StateObject private var camera = CameraModel()
    @StateObject private var tracker = RideStickerTracker()
    @Environment(\.scenePhase) private var scenePhase
    @State private var mode: CaptureMode = .video(30)
    @State private var delay = 0
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var stickerOn = false
    @State private var showStickerNotice = false
    @State private var showStickerStyles = false
    @State private var askRemoveTempo = false
    @ObservedObject private var tempoLook = RideStickerLook.shared
    @State private var showSounds = false
    @State private var recordingFailed = false
    @State private var showLongInfo = false
    @AppStorage("rideverse.camera.grid") private var grid = false
    @State private var pinchBase: CGFloat?
    @State private var draftThumbnail: UIImage?

    private var modes: [(CaptureMode, String)] {
        var list: [(CaptureMode, String)] = []
        list.append((.video(ShortVideo.plusMaxDurationSeconds), featureText("2 Min.", "2 min")))
        list.append((.video(ShortVideo.freeMaxDurationSeconds), featureText("30 Sek.", "30 s")))
        list.append((.video(15), featureText("15 Sek.", "15 s")))
        list.append((.photo, featureText("Foto", "Photo")))
        list.append((.text, "Text"))
        return list
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    if camera.denied { deniedView }
                    else {
                        CameraPreview(session: camera.session)
                            .onTapGesture(count: 2) { camera.flip() }
                            .gesture(MagnificationGesture()
                                .onChanged { value in
                                    if pinchBase == nil { pinchBase = camera.zoom }
                                    camera.setZoom((pinchBase ?? 1) * value)
                                }
                                .onEnded { _ in pinchBase = nil })
                        if grid { gridLines }
                    }
                    overlayControls
                    if countdown > 0 {
                        Text("\(countdown)").font(.system(size: 96, weight: .black)).foregroundColor(.white).shadow(radius: 10)
                            .id(countdown)
                            .transition(.scale(scale: 1.6).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: countdown)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
                bottomBar
            }
        }
        .environment(\.colorScheme, .dark)
        .task { await loadDraftThumbnail() }
        .alert(featureText("Die Aufnahme konnte nicht gespeichert werden. Prüfe den freien Speicher.", "The recording could not be saved. Check your free storage."), isPresented: $recordingFailed) { Button("OK", role: .cancel) {} }
        .task {
            camera.onVideo = { url in
                camera.stopMusic()
                tracker.endRecording()
                onVideo(url, stickerOn ? tracker.samples : [])
            }
            camera.onPhoto = { data in onPhoto(data) }
            camera.onFailure = { tracker.endRecording(); recordingFailed = true }
            camera.onRecordingStarted = { camera.playMusic() }
            await camera.start()
            camera.configureAudio(withSound: soundURL != nil)
        }
        // Auch bei abgebrochener Aufnahme verstummt die Musik.
        .onChange(of: camera.isRecording) { recording in if !recording { camera.stopMusic() } }
        // Sound gewählt = Mikrofon aus, Sound entfernt = Mikrofon wieder an. Bei offener Auswahl erst nach dem Schließen.
        .onChange(of: soundURL) { url in if !showSounds { camera.configureAudio(withSound: url != nil) } }
        .onDisappear { countdownTask?.cancel(); camera.stopMusic(); camera.stop(); tracker.stop() }
        .onChange(of: scenePhase) { phase in
            if phase == .background { camera.stopRecording() }
        }
        .overlay {
            if stickerOn && !tracker.denied {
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
        }
        .confirmationDialog(featureText("Tempo-Sticker", "Speed sticker"), isPresented: $askRemoveTempo, titleVisibility: .visible) {
            Button(featureText("Sticker löschen", "Delete sticker"), role: .destructive) { stickerOn = false; tracker.stop() }
            Button(featureText("Anderes Design", "Change style")) { showStickerStyles = true }
        }
        .sheet(isPresented: $showStickerStyles) {
            RideStickerSheet(active: stickerOn, onPick: { stickerOn = true; tracker.start() }, onOff: { stickerOn = false; tracker.stop() })
        }
        // Die Vorschau in der Sound-Auswahl stellt den Ton auf reine Wiedergabe; danach wieder auf Aufnahme.
        .sheet(isPresented: $showSounds, onDismiss: { camera.configureAudio(withSound: soundURL != nil) }) {
            VideoSoundPicker { url, title, sourceVideoId, sourceUid, sourceUsername in
                soundURL = url; soundTitle = title
                soundSourceVideoId = sourceVideoId; soundSourceUid = sourceUid; soundSourceUsername = sourceUsername
            }
        }
        .sheet(isPresented: $showLongInfo) {
            NavigationStack {
                CreatorAccessView(user: user)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { showLongInfo = false } } }
            }
            .presentationDetents([.medium])
        }
        .alert(featureText("Tempo im Video", "Speed in your video"), isPresented: $showStickerNotice) {
            Button(featureText("Verstanden", "Got it")) { showStickerStyles = true }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Halte dich an die Verkehrsregeln und bediene das Handy nicht während der Fahrt.", "Obey traffic laws and do not operate your phone while riding."))
        }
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
        .foregroundColor(.white).padding(RVSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var overlayControls: some View {
        VStack {
            if camera.isRecording { recordingBar }
            HStack(alignment: .top) {
                Button(action: onClose) { Image(systemName: "xmark").font(.title2.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(featureText("Schließen", "Close"))
                Spacer()
                SoundPill(title: soundURL == nil ? nil : soundTitle, onPick: { showSounds = true }, onRemove: { soundURL = nil; soundTitle = ""; soundSourceVideoId = nil; soundSourceUid = nil; soundSourceUsername = nil })
                    .disabled(camera.isRecording)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            HStack(alignment: .top) {
                Spacer()
                VStack(spacing: RVSpacing.l) {
                    CreateTool(icon: "arrow.triangle.2.circlepath", title: featureText("Drehen", "Flip")) { camera.flip() }
                    CreateTool(icon: camera.torchOn ? "bolt.fill" : "bolt.slash", title: featureText("Blitz", "Flash")) { camera.toggleTorch() }
                    CreateTool(icon: "timer", title: delay == 0 ? featureText("Timer", "Timer") : "\(delay) s") { delay = delay == 0 ? 3 : delay == 3 ? 10 : 0 }
                    CreateTool(icon: "speedometer", title: featureText("Tempo", "Speed"), active: stickerOn) {
                        if stickerOn { showStickerStyles = true } else { showStickerNotice = true }
                    }
                    CreateTool(icon: "squareshape.split.3x3", title: featureText("Raster", "Grid"), active: grid) { grid.toggle() }
                }
                .disabled(camera.isRecording)
            }
            Spacer()
            if stickerOn {
                if tracker.denied {
                    Text(featureText("Ohne Standortberechtigung kein Tempo.", "No speed without location access.")).font(.footnote).foregroundColor(.white)
                }
            }
            if soundURL != nil {
                Label(soundHint, systemImage: "mic.slash.fill")
                    .font(.caption.weight(.bold)).foregroundColor(AppColor.pulse)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 3)
            }
            zoomBar
            modeBar.opacity(camera.isRecording ? 0 : 1)
            shutter.padding(.vertical, RVSpacing.l)
        }
        .foregroundColor(.white)
        .padding(RVSpacing.m)
    }

    private var soundHint: String {
        featureText("Mikrofon aus – die Musik läuft mit.\nEinsprechen kannst du danach mit „Nachvertonen“.",
                    "Microphone off – the music plays along.\nAdd your voice afterwards with “Voiceover”.")
    }

    private var maxSeconds: Int {
        if case .video(let seconds) = mode { return seconds }
        return 0
    }

    /// Fortschritt und verbleibende Zeit während der Aufnahme.
    private var recordingBar: some View {
        VStack(spacing: RVSpacing.s) {
            ProgressView(value: min(camera.elapsed, Double(max(1, maxSeconds))), total: Double(max(1, maxSeconds)))
                .tint(AppColor.pulse)
            HStack(spacing: RVSpacing.s) {
                Circle().fill(AppColor.signal).frame(width: 9, height: 9)
                    .opacity(Int(camera.elapsed * 2) % 2 == 0 ? 1 : 0.3)
                Text(clock(camera.elapsed) + " / " + clock(Double(maxSeconds)))
                    .font(.subheadline.weight(.bold).monospacedDigit())
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.xs)
            .background(Color.black.opacity(0.55), in: Capsule())
        }
    }

    private func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    private var zoomBar: some View {
        HStack(spacing: RVSpacing.s) {
            ForEach([1, 2, 3], id: \.self) { factor in
                let active = Int(camera.zoom) == factor
                Button { camera.setZoom(CGFloat(factor)); RVHaptic.light() } label: {
                    Text(active ? String(format: "%.1f×", Double(camera.zoom)) : "\(factor)×")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundColor(active ? AppColor.pulse : .white)
                        .frame(width: 44, height: 36)
                        .background(Color.black.opacity(0.5), in: Capsule())
                }
            }
        }
        .opacity(camera.denied ? 0 : 1)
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
            .stroke(Color.white.opacity(0.4), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    @MainActor private func loadDraftThumbnail() async {
        guard hasDraft else { return }
        if let url = ComposerDraft.video(user.uid) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 160, height: 160)
            draftThumbnail = await Task.detached(priority: .utility) {
                (try? generator.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
            }.value
        } else if let data = ComposerDraft.image(user.uid) {
            draftThumbnail = UIImage(data: data)
        }
    }

    private var modeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(modes.indices, id: \.self) { index in
                    let item = modes[index]
                    Button {
                        if item.0 == .text { onText() }
                        else if item.0 == .video(ShortVideo.plusMaxDurationSeconds) && !isPlus { showLongInfo = true }
                        else { mode = item.0 }
                    } label: {
                        Text(item.1).font(.subheadline.weight(.bold))
                            .foregroundColor(mode == item.0 ? .black : .white)
                            .padding(.horizontal, RVSpacing.m).padding(.vertical, 6)
                            .background(mode == item.0 ? Color.white : Color.clear, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    private var shutter: some View {
        Button(action: shutterTapped) {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 5).frame(width: 78, height: 78)
                if camera.isRecording { RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xFF3B5C)).frame(width: 32, height: 32) }
                else { Circle().fill(mode == .photo ? Color.white : Color(hex: 0xFF3B5C)).frame(width: 62, height: 62) }
            }
            .contentShape(Circle())
        }
        .disabled(camera.denied)
        .accessibilityLabel(camera.isRecording ? featureText("Aufnahme stoppen", "Stop recording") : featureText("Aufnehmen", "Record"))
    }

    private var bottomBar: some View {
        HStack {
            Button(action: onGallery) {
                VStack(spacing: 2) {
                    Image(systemName: "photo.on.rectangle").font(.title2)
                    Text(featureText("Galerie", "Gallery")).font(.caption2)
                }
                .frame(width: 70)
                .contentShape(Rectangle())
            }
            Spacer()
            Text(featureText("KAMERA", "CAMERA")).font(.subheadline.weight(.bold))
            Spacer()
            if hasDraft {
                Button(action: onDraft) {
                    VStack(spacing: 2) {
                        if let draftThumbnail {
                            Image(uiImage: draftThumbnail).resizable().scaledToFill()
                                .frame(width: 30, height: 30)
                                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                                .allowsHitTesting(false)
                        } else {
                            Image(systemName: "tray.full").font(.title2)
                        }
                        Text(featureText("Entwurf", "Draft")).font(.caption2)
                    }
                    .frame(width: 70)
                    .contentShape(Rectangle())
                }
            } else {
                Color.clear.frame(width: 70, height: 1)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
        .disabled(camera.isRecording)
    }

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
        switch mode {
        case .photo: camera.takePhoto()
        case .video(let seconds):
            if stickerOn { tracker.beginRecording() }
            // Kopfhörer können inzwischen an- oder abgesteckt sein.
            camera.configureAudio(withSound: soundURL != nil)
            camera.prepareMusic(soundURL)
            camera.startRecording(maxSeconds: seconds)
        case .text: onText()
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
                Label(title ?? featureText("Sound hinzufügen", "Add sound"), systemImage: "music.note")
                    .font(.subheadline.weight(.bold)).lineLimit(1)
                    .padding(.leading, RVSpacing.l).padding(.trailing, title == nil ? RVSpacing.l : RVSpacing.xs)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            if title != nil {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                        .frame(width: 40, height: 38).contentShape(Rectangle())
                }
                .accessibilityLabel(featureText("Sound entfernen", "Remove sound"))
            }
        }
        .foregroundColor(.white)
        .frame(maxWidth: 220)
        .background(Color.black.opacity(0.5), in: Capsule())
    }
}

/// Ein Werkzeug in der rechten Leiste.
struct CreateTool: View {
    let icon: String
    let title: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 24, weight: .semibold)).frame(height: 28)
                Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundColor(active ? AppColor.pulse : .white)
            .frame(width: 60)
            .contentShape(Rectangle())
            .shadow(color: .black.opacity(0.6), radius: 3)
        }
        .accessibilityLabel(title)
    }
}
