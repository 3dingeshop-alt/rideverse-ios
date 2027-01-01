import SwiftUI
import AVKit

/// Höchstens ein Foto-Sound gleichzeitig; „stumm“ gilt für alle Fotobeiträge.
@MainActor final class PhotoSoundPlayer: ObservableObject {
    static let shared = PhotoSoundPlayer()
    @Published private(set) var current = ""
    @Published var muted = UserDefaults.standard.bool(forKey: "rideverse.photoSoundMuted") {
        didSet { UserDefaults.standard.set(muted, forKey: "rideverse.photoSoundMuted"); player.isMuted = muted }
    }
    private let player = AVPlayer()
    private var loop: NSObjectProtocol?

    private init() {
        // Tab gewechselt oder App im Hintergrund: auch der Foto-Sound hält an.
        NotificationCenter.default.addObserver(forName: .ridiversePauseVideos, object: nil, queue: .main) { [weak player = self.player] _ in
            player?.pause()
        }
    }

    func play(_ id: String, _ url: URL) {
        // Schon geladen: nach einer Pause an derselben Stelle weiter.
        guard current != id else { player.play(); return }
        stop(current)
        current = id
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.isMuted = muted
        loop = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak player = self.player] _ in
            player?.seek(to: .zero); player?.play()
        }
        player.play()
    }

    func pause(_ id: String) { if current == id { player.pause() } }

    func stop(_ id: String) {
        guard current == id, !id.isEmpty else { return }
        player.pause(); player.replaceCurrentItem(with: nil); current = ""
        if let loop { NotificationCenter.default.removeObserver(loop) }
        loop = nil
    }
}

/// Fotos eines Beitrags zum Wischen (wie bei TikTok), auf Wunsch mit Sound.
struct PostMediaCarousel: View {
    let post: Post
    @ObservedObject private var sound = PhotoSoundPlayer.shared
    @State private var index = 0
    @State private var ratio: CGFloat = 4.0 / 5.0

    private var urls: [URL] {
        (post.imageUrls.isEmpty ? [post.imageUrl].compactMap { $0 } : post.imageUrls).compactMap(URL.init(string:))
    }

    var body: some View {
        if urls.count == 1 && post.soundUrl == nil {
            single(urls[0])
        } else if !urls.isEmpty {
            VStack(spacing: RVSpacing.xs) {
                // Die leere Fläche gibt die Größe vor, damit breite Bilder die Liste nicht verbreitern.
                Color.clear
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxHeight: 520)
                    .overlay {
                        TabView(selection: $index) {
                            ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                                CachedAsyncImage(url: url) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                                    } else { AppColor.surfaceElevated }
                                }.tag(offset)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                    }
                    .background(AppColor.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if urls.count > 1 {
                            Text("\(index + 1)/\(urls.count)").font(.caption.weight(.semibold).monospacedDigit()).foregroundColor(.white)
                                .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
                                .background(Color.black.opacity(0.55), in: Capsule()).padding(RVSpacing.s)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if post.soundUrl != nil {
                            Button { toggle() } label: {
                                Image(systemName: sound.current == post.id && !sound.muted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                    .foregroundColor(.white).frame(width: 36, height: 36).background(Color.black.opacity(0.55), in: Circle())
                            }
                            .buttonStyle(.plain).padding(RVSpacing.s)
                            .accessibilityLabel(featureText("Ton an oder aus", "Sound on or off"))
                        }
                    }
                if urls.count > 1 {
                    HStack(spacing: RVSpacing.xs) {
                        ForEach(urls.indices, id: \.self) { dot in
                            Circle().fill(dot == index ? AppColor.accent : AppColor.separator).frame(width: 6, height: 6)
                        }
                    }.accessibilityHidden(true)
                }
                if let title = post.soundTitle, post.soundUrl != nil {
                    Label(title, systemImage: "music.note").font(.caption).foregroundColor(AppColor.textSecondary)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onAppear { start() }
            .onDisappear { sound.stop(post.id) }
        }
    }

    private func single(_ url: URL) -> some View {
        // .fit: das ganze Bild bleibt sichtbar, die Höhe passt sich dem Bild an.
        CachedAsyncImage(url: url) { phase in
            switch phase {
            // Rundung am Bild selbst, damit auch schmale Bilder runde Ecken haben.
            case .success(let image): image.resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            default: Rectangle().fill(AppColor.surfaceElevated).frame(height: 220)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: 520)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    private func start() {
        guard let value = post.soundUrl, let url = URL(string: value) else { return }
        let id = post.id
        // Einen Schritt später: Beim Wechsel vom Videofeed hält dieser im selben Durchlauf noch alle Player an.
        DispatchQueue.main.async { PhotoSoundPlayer.shared.play(id, url) }
    }

    private func toggle() {
        if sound.current != post.id { sound.muted = false; start() }
        else { sound.muted.toggle() }
    }
}
