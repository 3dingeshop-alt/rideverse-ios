import SwiftUI
import PhotosUI
import AVKit
import FirebaseAuth
import FirebaseFunctions

/// Video-Storys: Zuschneiden auf höchstens 15 Sekunden und verkleinern vor dem Hochladen.
/// Der Server prüft Typ, Länge und Größe erneut anhand der Datei.
enum StoryVideoExport {
    static let maxSeconds: Double = 15
    private static let maxVideoBytes = 5_500_000
    private static let maxPosterBytes = 700_000

    /// H.264-MP4 mit etwa 540p ohne Aufnahmeort. Ist die Datei zu groß, folgt die nächstkleinere Stufe.
    static func video(from url: URL, start: Double) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let total = CMTimeGetSeconds(try await asset.load(.duration))
        guard total.isFinite, total > 0 else { throw FeedRepositoryError.unreadableMedia }
        let length = min(maxSeconds, total)
        let begin = max(0, min(start, total - length))
        let range = CMTimeRange(start: CMTime(seconds: begin, preferredTimescale: 600),
                                duration: CMTime(seconds: length, preferredTimescale: 600))
        for preset in [AVAssetExportPreset960x540, AVAssetExportPreset640x480, AVAssetExportPresetMediumQuality] {
            try Task.checkCancellation()
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            let output = FileManager.default.temporaryDirectory.appendingPathComponent("story-\(UUID().uuidString).mp4")
            session.outputURL = output
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            session.timeRange = range
            session.metadataItemFilter = AVMetadataItemFilter.forSharing()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { continuation.resume() }
            }
            if session.status == .completed,
               let size = (try? output.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maxVideoBytes {
                return output
            }
            try? FileManager.default.removeItem(at: output)
        }
        throw FeedRepositoryError.unreadableMedia
    }

    /// Erstes Bild als JPEG; ältere App-Versionen zeigen nur dieses Bild.
    static func poster(of url: URL) async throws -> Data {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        let image = UIImage(cgImage: try generator.copyCGImage(at: .zero, actualTime: nil))
        for quality in [0.75, 0.55, 0.35] {
            if let data = image.jpegData(compressionQuality: CGFloat(quality)), data.count <= maxPosterBytes { return data }
        }
        throw FeedRepositoryError.unreadableMedia
    }
}

/// Video aus der Galerie wählen, bei längeren Videos den 15-Sekunden-Ausschnitt festlegen und als Story veröffentlichen.
struct StoryVideoSheet: View {
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var source: URL?
    @State private var total: Double = 0
    @State private var start: Double = 0
    @State private var player = AVPlayer()
    @State private var loading = false
    @State private var busy = false
    @State private var error: String?

    init(onDone: @escaping () -> Void) { self.onDone = onDone }

    var body: some View {
        NavigationStack {
            VStack(spacing: RVSpacing.l) {
                if source != nil {
                    VideoPlayer(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer()
                    if loading { ProgressView().tint(AppColor.accent) }
                    Spacer()
                }
                if total > StoryVideoExport.maxSeconds {
                    VStack(alignment: .leading, spacing: RVSpacing.xs) {
                        Text(featureText("15 Sekunden ab Sekunde \(Int(start))", "15 seconds starting at second \(Int(start))"))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                        Slider(value: $start, in: 0...(total - StoryVideoExport.maxSeconds))
                            .tint(AppColor.accent)
                            .disabled(busy)
                    }
                }
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error).multilineTextAlignment(.center) }
                PhotosPicker(selection: $item, matching: .videos) {
                    Text(source == nil ? featureText("Video auswählen", "Choose video") : featureText("Anderes Video", "Different video"))
                        .font(.headline).foregroundColor(AppColor.accent)
                }
                .disabled(busy || loading)
                Button { Task { await publish() } } label: {
                    ZStack {
                        if busy { ProgressView().tint(AppColor.onBrand) }
                        else { Text(featureText("Als Story teilen", "Share to story")).font(.headline).foregroundColor(AppColor.onBrand) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 50).background(AppColor.pulse, in: Capsule())
                }
                .disabled(source == nil || busy || loading)
            }
            .padding(RVSpacing.l)
            .navigationTitle(featureText("Video-Story", "Video story"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(featureText("Abbrechen", "Cancel")) { dismiss() }.disabled(busy)
                }
            }
        }
        .rideverseAppearance()
        .interactiveDismissDisabled(busy)
        .onChange(of: item) { value in Task { await load(value) } }
        .onChange(of: start) { value in
            player.seek(to: CMTime(seconds: value, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        .onDisappear {
            player.pause()
            if let source { try? FileManager.default.removeItem(at: source) }
        }
    }

    @MainActor private func load(_ value: PhotosPickerItem?) async {
        guard let value else { return }
        loading = true; error = nil
        defer { loading = false }
        player.pause()
        do {
            guard let picked = try await value.loadTransferable(type: PickedVideo.self) else { throw FeedRepositoryError.unreadableMedia }
            let seconds = CMTimeGetSeconds(try await AVURLAsset(url: picked.url).load(.duration))
            guard seconds.isFinite, seconds > 0 else { throw FeedRepositoryError.unreadableMedia }
            if let source { try? FileManager.default.removeItem(at: source) }
            source = picked.url
            total = seconds
            start = 0
            player.replaceCurrentItem(with: AVPlayerItem(url: picked.url))
            player.play()
        } catch {
            self.error = featureText("Das Video konnte nicht geladen werden.", "The video could not be loaded.")
        }
    }

    @MainActor private func publish() async {
        guard !busy, let source, let uid = Auth.auth().currentUser?.uid else { return }
        busy = true; error = nil
        defer { busy = false }
        player.pause()
        do {
            let video = try await StoryVideoExport.video(from: source, start: start)
            defer { try? FileManager.default.removeItem(at: video) }
            let poster = try await StoryVideoExport.poster(of: video)
            let data = try Data(contentsOf: video)
            try await StoryRepository().publishVideo(data, poster: poster, expectedUid: uid)
            onDone()
            dismiss()
        } catch {
            self.error = message(for: error)
        }
    }

    /// Ablehnungen des Servers (Länge, Format, Tageslimit) bringen ihren eigenen Text mit.
    private func message(for error: Error) -> String {
        let value = error as NSError
        if value.domain == FunctionsErrorDomain,
           value.code == FunctionsErrorCode.invalidArgument.rawValue || value.code == FunctionsErrorCode.resourceExhausted.rawValue {
            return value.localizedDescription
        }
        return featureText("Story konnte nicht veröffentlicht werden. Prüfe die Verbindung.", "Could not publish story. Check your connection.")
    }
}

/// Spielt das Video einer Story im Betrachter; der Fortschritt folgt der Abspielzeit.
@MainActor final class StoryVideoController: ObservableObject {
    let player = AVPlayer()
    private var expectedSeconds: Double = 0

    var failed: Bool { player.currentItem?.status == .failed }

    var progress: Double {
        guard let item = player.currentItem else { return 0 }
        let own = CMTimeGetSeconds(item.duration)
        let total = own.isFinite && own > 0 ? own : expectedSeconds
        let time = CMTimeGetSeconds(player.currentTime())
        guard total > 0, time.isFinite, time > 0 else { return 0 }
        return time >= total - 0.1 ? 1 : time / total
    }

    /// Bei Bild-Storys ist `address` leer; dann läuft kein Video.
    func load(_ address: String?, seconds: Double?) {
        stop()
        guard let address, let url = URL(string: address) else { return }
        expectedSeconds = seconds ?? StoryVideoExport.maxSeconds
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    func setPlaying(_ playing: Bool) {
        if playing {
            if player.timeControlStatus == .paused { player.play() }
        } else if player.timeControlStatus != .paused {
            player.pause()
        }
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

/// Videoebene ohne Bedienelemente; das Vorschaubild darunter bleibt bis zum ersten Bild sichtbar.
struct StoryVideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> StoryPlayerUIView {
        let view = StoryPlayerUIView()
        if let layer = view.layer as? AVPlayerLayer {
            layer.player = player
            layer.videoGravity = .resizeAspect
        }
        return view
    }

    func updateUIView(_ uiView: StoryPlayerUIView, context: Context) {}
}

final class StoryPlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}
