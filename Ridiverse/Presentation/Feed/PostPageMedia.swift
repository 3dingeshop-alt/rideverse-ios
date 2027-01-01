import SwiftUI

extension Post {
    /// Alle Bilder; ältere Beiträge kennen nur `imageUrl`.
    var mediaUrls: [URL] {
        (imageUrls.isEmpty ? [imageUrl].compactMap { $0 } : imageUrls).compactMap { URL(string: $0) }
    }
}

/// Beitrag als bildschirmfüllende Seite im gemeinsamen Feed: Bilder im Originalformat vor unscharfem Hintergrund oder
/// großer Text. Knöpfe liegen bewusst nicht hier, sondern über der Tippfläche (`PostPageCaption`, Aktionsleiste).
struct PostPageMedia: View {
    let post: Post
    /// Diese Seite ist die aktuelle im Pager (auch wenn der Feed gerade verdeckt ist).
    let isCurrent: Bool
    /// Zu sehen und nicht angehalten.
    let isPlaying: Bool
    let bottomInset: CGFloat

    @Environment(\.scenePhase) private var scenePhase
    @State private var index = 0

    private enum SoundState { case play, pause, stop }
    private var soundState: SoundState {
        guard isCurrent else { return .stop }
        return isPlaying && scenePhase == .active ? .play : .pause
    }

    var body: some View {
        let urls = post.mediaUrls
        ZStack {
            if urls.isEmpty {
                textPage
            } else {
                backdrop(urls[min(index, urls.count - 1)])
                if urls.count == 1 { photo(urls[0]) } else { gallery(urls) }
            }
        }
        .onAppear { if isCurrent { releaseSplash() }; apply(soundState) }
        .onChange(of: isCurrent) { current in if current { releaseSplash() } }
        .onChange(of: soundState) { state in apply(state) }
        .onDisappear { PhotoSoundPlayer.shared.stop(post.id) }
    }

    /// Ohne Video gibt es keinen Player, der den Startbildschirm freigibt.
    private func releaseSplash() {
        if !StartupReadiness.shared.ready { StartupReadiness.shared.ready = true }
    }

    private func apply(_ state: SoundState) {
        guard let value = post.soundUrl, let url = URL(string: value) else { return }
        let id = post.id
        switch state {
        case .play:
            // Einen Schritt später: Beim Tab-Wechsel hält RootView im selben Durchlauf noch alle Player an.
            DispatchQueue.main.async { PhotoSoundPlayer.shared.play(id, url) }
        case .pause: PhotoSoundPlayer.shared.pause(id)
        case .stop: PhotoSoundPlayer.shared.stop(id)
        }
    }

    private func backdrop(_ url: URL) -> some View {
        GeometryReader { geometry in
            CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .blur(radius: 28).opacity(0.4).clipped()
                        // Einmal fertig gerechnet statt bei jedem Bild darüber neu.
                        .drawingGroup()
                } else { Color.black }
            }
        }
        .id(url)
        .allowsHitTesting(false)
    }

    private func photo(_ url: URL) -> some View {
        CachedAsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                    .padding(.horizontal, RVSpacing.s)
            } else if phase.error != nil {
                Image(systemName: "photo").font(.largeTitle).foregroundColor(AppColor.onMediaMuted)
            } else {
                ProgressView().tint(AppColor.onMedia)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Bleibt innerhalb des sicheren Bereichs, sonst verschiebt iOS die Seiten der Galerie.
    private func gallery(_ urls: [URL]) -> some View {
        TabView(selection: $index) {
            ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                photo(url).tag(offset)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay(alignment: .bottom) {
            HStack(spacing: RVSpacing.xs) {
                ForEach(urls.indices, id: \.self) { dot in
                    Circle().fill(dot == index ? AppColor.onMedia : AppColor.onMedia.opacity(0.35)).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
            .background(Color.black.opacity(0.45), in: Capsule())
            .allowsHitTesting(false)
        }
        .padding(.top, DeviceSafeArea.top)
        .padding(.bottom, bottomInset + RVSpacing.xxl)
    }

    private var textPage: some View {
        ZStack {
            AppColor.brandGradient.opacity(0.35)
            Text(post.text)
                .font(post.text.count > 160 ? Font.title3.weight(.semibold) : Font.title.weight(.bold))
                .foregroundColor(AppColor.onMedia)
                .multilineTextAlignment(.center)
                .lineLimit(14)
                .minimumScaleFactor(0.7)
                .padding(.leading, RVSpacing.xl)
                // Rechts liegt die Aktionsleiste.
                .padding(.trailing, 84)
        }
        .allowsHitTesting(false)
    }
}

/// Beschreibung, Link und Sound eines Beitrags unten links. Liegt über der Tippfläche, damit die Knöpfe beim ersten Tipp reagieren.
struct PostPageCaption: View {
    let post: Post
    @ObservedObject private var sound = PhotoSoundPlayer.shared
    @State private var showsFullText = false

    /// Ab hier zeigen Textseite bzw. ausgeklappte Beschreibung nicht mehr sicher alles.
    private var isLong: Bool { post.text.count > 320 || post.text.filter { $0 == "\n" }.count > 9 }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(rvPostAge(post.createdAtEpochMillis)).font(.caption).foregroundColor(AppColor.onMediaMuted)
            if !post.mediaUrls.isEmpty && !post.text.isEmpty { ExpandableCaption(text: post.text) }
            if isLong {
                Button { showsFullText = true } label: {
                    Text(featureText("Ganzen Text lesen", "Read full text"))
                        .font(.caption.weight(.semibold)).foregroundColor(AppColor.onMedia)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                        .background(AppColor.onMedia.opacity(0.2), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if let link = firstURL(in: post.text) { LinkPreviewCard(url: link) }
            if post.soundUrl != nil { soundButton }
        }
        .sheet(isPresented: $showsFullText) {
            ScrollView {
                Text(MentionLinker.attributed(post.text))
                    .font(.body).foregroundColor(AppColor.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(RVSpacing.xl)
            }
            .opensMentionedProfiles()
            .background(RVBackdrop())
            .presentationDetents([.medium, .large])
            .rideverseAppearance()
        }
    }

    /// Ton an/aus gilt für alle Beiträge mit Sound.
    private var soundButton: some View {
        Button { sound.muted.toggle() } label: {
            HStack(spacing: RVSpacing.s) {
                Image(systemName: sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                Image(systemName: "music.note").font(.caption2)
                Text(soundTitle).lineLimit(1)
            }
            .font(.caption.weight(.semibold)).foregroundColor(AppColor.onMedia)
            .padding(.horizontal, RVSpacing.m).frame(minHeight: 36)
            .background(Color.black.opacity(0.45), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(featureText("Ton an oder aus", "Sound on or off"))
        .accessibilityValue(sound.muted ? featureText("Aus", "Off") : featureText("An", "On"))
    }

    private var soundTitle: String {
        guard let title = post.soundTitle, !title.isEmpty else { return featureText("Sound", "Sound") }
        return title
    }
}
