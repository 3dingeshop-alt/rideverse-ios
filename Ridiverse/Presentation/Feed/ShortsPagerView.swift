import SwiftUI
import AVFoundation

private struct PageFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct PagingBehavior: ViewModifier {
    let pageHeight: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollTargetBehavior(OnePagePaging(pageHeight: pageHeight))
        } else {
            content
        }
    }
}

private struct PagingLayout: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollTargetLayout()
        } else {
            content
        }
    }
}

/// Vollbild-Pager (TikTok-Stil): jede Seite ist ein Video oder ein Beitrag (Bilder/Text); die Seite, die der Bildschirmmitte am
/// nächsten ist, spielt ab. Ab iOS 17 rastet das Scrollen seitenweise ein.
struct ShortsPagerView: View {
    let items: [FeedItem]
    let user: User
    @ObservedObject var vm: FeedViewModel
    let isFeedActive: Bool
    /// Anzeigen zwischen den Seiten; nur der Hauptfeed übergibt einen eigenen Koordinator.
    @ObservedObject var ads: FeedAdCoordinator = .disabled
    /// Höhe der Kopfleiste samt Statusleiste, die eine Anzeige nicht verdecken darf.
    var adTopInset: CGFloat = 0
    let onAuthorTap: (String) -> Void

    @State private var activeId: String?
    @AppStorage("feedAutoAdvance") private var autoAdvance = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.rvTabBarHeight) private var tabBarHeight

    /// Das Video läuft bis zum Bildschirmrand: unten Home-Indikator plus schwebende Tab-Leiste freihalten.
    private var homeIndicatorInset: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.safeAreaInsets.bottom ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(ads.pages(items)) { page in
                            pageContent(page, proxy: scrollProxy)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .id(page.id)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: PageFramesKey.self,
                                        value: [page.id: proxy.frame(in: .named("shortsPager"))]
                                    )
                                }
                            )
                        }
                    }
                    .modifier(PagingLayout())
                    .background(PagerScrollBrake())
                }
                .modifier(PagingBehavior(pageHeight: geo.size.height))
                .coordinateSpace(name: "shortsPager")
                .task(id: vm.searchFocusId) {
                    guard let target = vm.searchFocusId else { return }
                    await Task.yield()
                    scrollProxy.scrollTo(target, anchor: .center)
                    activeId = target
                    vm.searchFocusId = nil
                }
                .onPreferenceChange(PageFramesKey.self) { frames in
                    let center = geo.size.height / 2
                    guard let best = frames.min(by: { abs($0.value.midY - center) < abs($1.value.midY - center) }) else { return }
                    if activeId != best.key {
                        activeId = best.key

                    }
                }
            }
        }
        // Das Video läuft unter der schwebenden Tab-Leiste weiter (kein schwarzer Streifen); `bottomInset` hält Bedienelemente frei.
        .ignoresSafeArea(edges: [.top, .bottom])
        .onAppear { prepareSound(); if activeId == nil { activeId = items.first?.id } }
        .onChange(of: items.count) { _ in
            if activeId == nil { activeId = items.first?.id }
        }
        // Nachladen, sobald hinter dieser Seite kaum noch Passendes wartet (sonst endet der Feed nach der ersten Ladung).
        .onChange(of: activeId) { id in
            guard let id else { return }
            if id.hasPrefix(FeedPage.adPrefix) { vm.feedChromeQuiet = false } else { vm.loadMoreIfNeeded(after: id) }
            ads.pageShown(id, items: items, user: user)
        }
        .onChange(of: isFeedActive) { active in
            if active { prepareSound() } else { pauseAllPlayers() }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { pauseAllPlayers() }
        }
        .onDisappear { pauseAllPlayers() }
    }

    @ViewBuilder
    private func pageContent(_ page: FeedPage, proxy: ScrollViewProxy) -> some View {
        switch page {
        case .item(let item):
            ReportedContent(key: "\(item.isVideo ? "shorts" : "posts")/\(item.id)", fullscreen: true) {
                ShortPage(
                    item: item,
                    user: user,
                    vm: vm,
                    isFeedActive: isFeedActive,
                    isActive: activeId == item.id,
                    bottomInset: tabBarHeight + homeIndicatorInset,
                    onAuthorTap: onAuthorTap,
                    autoAdvance: $autoAdvance,
                    onVideoEnded: { advance(after: item.id, proxy: proxy) }
                )
            }
        case .ad(let id, let ad):
            FeedAdPage(ad: ad, isActive: isFeedActive && activeId == id, topInset: adTopInset,
                       bottomInset: tabBarHeight + homeIndicatorInset, autoAdvance: autoAdvance,
                       onEnded: { advance(after: id, proxy: proxy) })
        }
    }

    /// „Automatisch weiter“: nur für die sichtbare Seite und nicht, während Kommentare offen sind.
    private func advance(after id: String, proxy: ScrollViewProxy) {
        let pages = ads.pages(items)
        guard autoAdvance, isFeedActive, activeId == id, vm.commentsItem == nil,
              let index = pages.firstIndex(where: { $0.id == id }), index + 1 < pages.count else { return }
        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(pages[index + 1].id, anchor: .center) }
    }

    /// Sicherheitshalber bei jedem Anzeigen: Wiedergabe mit Ton, auch mit Stummschalter.
    private func prepareSound() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func pauseAllPlayers() {
        NotificationCenter.default.post(name: .ridiversePauseVideos, object: nil)
    }
}

/// Eine Seite des Pagers: Video oder Beitrag, Autor/Beschreibung links unten, Aktionsleiste rechts.
private struct ShortPage: View {
    let item: FeedItem
    let user: User
    @ObservedObject var vm: FeedViewModel
    let isFeedActive: Bool
    let isActive: Bool
    /// Unterer Sicherheitsbereich (Tab-Leiste + Home-Indikator), über den das Video hinausläuft.
    let bottomInset: CGFloat
    let onAuthorTap: (String) -> Void
    @Binding var autoAdvance: Bool
    let onVideoEnded: () -> Void

    @State private var playback = VideoPlayback()
    @State private var paused = false
    @State private var hearts: [HeartTap] = []
    @ObservedObject private var energy = EnergySaver.shared

    /// iPhone schon leicht erwärmt oder Stromsparmodus: Hinter dem Video steht das unscharfe Vorschaubild statt eines mitlaufenden Doppels.
    private var stillBackdrop: Bool {
        guard energy.mild, case .video(let short) = item else { return false }
        return !(short.thumbnailUrl ?? "").isEmpty
    }

    private var isOwn: Bool { item.authorUid == user.uid }

    var body: some View {
        ZStack {
            // Tippen und Doppeltippen gelten nur für das Video; darüber liegende Knöpfe reagieren beim ersten Tipp.
            ZStack {
            Color.black

            if case .video(let short) = item, let thumbnail = short.thumbnailUrl, let url = URL(string: thumbnail) {
                GeometryReader { geometry in
                    CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill().frame(width: geometry.size.width, height: geometry.size.height).blur(radius: 28).opacity(0.4).clipped()
                                // Einmal fertig gerechnet statt bei jedem Videobild darüber neu weichgezeichnet.
                                .drawingGroup()
                        } else { Color.black }
                    }
                }.allowsHitTesting(false)
            }

            if item.isHiddenByModerator && isOwn {
                Label("Vom Moderator gesperrt – nur für dich sichtbar", systemImage: "eye.slash.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColor.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.7), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 58)
                    .allowsHitTesting(false)
            }

            if case .video(let short) = item, let url = URL(string: short.videoUrl), !short.videoUrl.isEmpty {
                if short.processingStatus == "processing" {
                    VStack(spacing: 12) {
                        ProgressView().tint(AppColor.accent)
                        Text(NSLocalizedString("feed_status_video_processing", comment: "Video is being processed"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                    }
                } else {
                    ShortVideoPlayer(url: url, isActive: isFeedActive && isActive && !paused,
                                     playback: playback, onEnded: onVideoEnded, stillBackdrop: stillBackdrop)
                }
            }

            if case .post(let post) = item {
                PostPageMedia(post: post, isCurrent: isActive, isPlaying: isFeedActive && isActive && !paused, bottomInset: bottomInset)
            }

            LinearGradient(
                colors: [Color.black.opacity(0), Color.black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 260)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2).onEnded { tap in
                    // Doppeltipp = Gefällt mir wie bei TikTok; Zurücknehmen geht nur über das Herz.
                    if !vm.isLiked(item, uid: user.uid) { Task { await vm.toggleLike(item, user: user) } } else { RVHaptic.light() }
                    hearts = Array(hearts.suffix(4)) + [HeartTap(point: tap.location)]
                }
                .exclusively(before: TapGesture().onEnded {
                    guard canPause else { return }
                    paused.toggle(); vm.feedChromeQuiet = !paused
                })
            )

            if paused {
                Image(systemName: "play.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.white)
                    .frame(width: 72, height: 72)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Circle())
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 1.4).combined(with: .opacity))
            }

            infoColumn
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                .padding(.leading, 16).padding(.trailing, 84).padding(.bottom, 24 + bottomInset)
                .frame(maxHeight: .infinity, alignment: .bottomLeading)
            actionRail.padding(.trailing, 10).padding(.bottom, 24 + bottomInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .animation(RVMotion.press, value: paused)
        .overlay {
            ZStack {
                ForEach(hearts) { tap in
                    HeartTapView(tap: tap) { hearts.removeAll { $0.id == tap.id } }
                }
            }
            .allowsHitTesting(false)
        }
        // Nach den Tipp-Gesten, damit Ziehen und Tippen auf dem Balken nicht pausieren oder liken.
        .overlay {
            if hasPlayableVideo { VideoPlaybackOverlay(playback: playback, bottomInset: bottomInset) }
        }
        .clipped()
        // Vorgeladene Nachbarseiten und ein verdeckter Feed: Profil-Animationen stehen, bis die Seite zu sehen ist.
        .environment(\.rvPageVisible, isFeedActive && isActive)
        .task(id:isFeedActive && isActive && !paused) {
            guard isFeedActive && isActive && !paused else {return}
            vm.feedChromeQuiet = false
            do {try await Task.sleep(nanoseconds:3_000_000_000);try Task.checkCancellation();vm.feedChromeQuiet = true;vm.recordWatchInterest(item.id)
                // Beiträge haben kein Videoende: bei „Automatisch weiter“ nach einigen Sekunden weiterblättern.
                if !item.isVideo {try await Task.sleep(nanoseconds:4_000_000_000);try Task.checkCancellation();onVideoEnded()}
            } catch {}
        }
        .onAppear { vm.watchLikes(item); if isFeedActive && isActive { vm.onItemViewed(item); reportSponsorView() } }
        .onChange(of: isActive) { active in if isFeedActive && active { vm.watchLikes(item); vm.onItemViewed(item); reportSponsorView() } }
    }

    /// V3: Sichtbares Sponsor-Video für die Reichweite melden (gebündelt, je Sitzung und Video einmal; zählt der Server).
    private func reportSponsorView() {
        if case .video(let short) = item, short.isSponsored { Task { await SponsorReach.shared.view(short.id) } }
    }

    /// Eigener aktueller Wert von `allowSoundReuse`, nur für eigene Videos (für die Umschalt-Aktion im Menü).
    private var ownAllowSoundReuse: Bool? {
        guard isOwn, case .video(let short) = item else { return nil }
        return short.allowSoundReuse
    }

    /// „Diesen Sound verwenden“ (#73): nur für Videos, deren Autor die Wiederverwendung nicht ausgeschaltet hat.
    private var useSoundAction: (() -> Void)? {
        guard case .video(let short) = item, short.allowSoundReuse else { return nil }
        return {
            Task {
                do { try await VideoSoundExtractor.requestReuse(of: short) }
                catch let blocked as SoundNotAllowedError { vm.errorToast = blocked.localizedDescription }
                catch { vm.errorToast = featureText("Der Sound konnte nicht übernommen werden.", "This sound could not be used.") }
            }
        }
    }

    /// Anhalten gibt es für Videos und für Beiträge mit Sound.
    private var canPause: Bool {
        if case .post(let post) = item { return post.soundUrl != nil }
        return true
    }

    private var hasPlayableVideo: Bool {
        guard case .video(let short) = item else { return false }
        return !short.videoUrl.isEmpty && short.processingStatus != "processing"
    }

    /// „Nicht interessiert“: nur für fremde Inhalte im Hauptfeed (nicht in der Profil-Wiedergabe).
    private var notInterestedAction: (() -> Void)? {
        guard !isOwn, vm.allowsLoadMore else { return nil }
        return {
            vm.notInterested(item)
            vm.toast = featureText("Ausgeblendet. Davon zeigen wir dir weniger.", "Hidden. We will show you less like this.")
        }
    }

    private var infoColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Name als Chip (ohne @-ID und ohne „Folge ich“-Pille – Folgen läuft über das Plus am Profilbild).
            HStack(spacing: 10) {
                Button {
                    onAuthorTap(item.authorUid)
                } label: {
                    UsernameLabel(username: item.authorUsername, isVerified: item.authorIsVerified, font: .headline.weight(.bold), color: .white,uid: item.authorUid, showHandle: false)
                }
            }
            // Pflicht-Kennzeichnung für Werbevideos von Sponsoren (Felder setzt nur der Server).
            if case .video(let short) = item, short.isSponsored {
                SponsoredLabel(sponsorName: short.sponsorName, linkUrl: short.sponsorLinkUrl, shortId: short.id)
            }
            if case .video(let short) = item, !short.caption.isEmpty {
                ExpandableCaption(text: short.caption)
            }
            if case .post(let post) = item { PostPageCaption(post: post) }
            // Sound-Wiederverwendung (#73): zeigt, von wem der Ton stammt, wenn dieses Video ihn übernommen hat.
            if case .video(let short) = item, let sourceUsername = short.soundSourceUsername {
                HStack(spacing: 4) {
                    Image(systemName: "music.note").font(.caption2)
                    Text(featureText("Sound von @", "Sound by @") + sourceUsername)
                        .font(.caption).lineLimit(1)
                }
                .foregroundColor(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actionRail: some View {
        VStack(spacing: 14) {
            ZStack(alignment: .bottom) {
                Button {
                    onAuthorTap(item.authorUid)
                } label: {
                    AuthorAvatar(avatarUrl: item.authorAvatarUrl, username: item.authorUsername, size: 46, uid: item.authorUid)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                }
                if !isOwn {
                    AvatarFollowBadge(following: vm.followingUids.contains(item.authorUid)) {
                        Task { await vm.toggleFollow(authorUid: item.authorUid, user: user) }
                    }
                    .offset(y: 14)
                }
            }
            .padding(.bottom, isOwn ? 0 : 10)

            Button {
                Task { await vm.toggleLike(item, user: user) }
            } label: {
                VStack(spacing: 2) {
                    LikeHeart(liked: vm.isLiked(item, uid: user.uid), size: 28, idleIcon: "heart.fill", idleColor: Color.white.opacity(0.92))
                        .frame(width: 46, height: 46)
                        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                    RollingCount(value: vm.displayLikeCount(item, uid: user.uid))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                }
            }
            .buttonStyle(RVPressStyle(scale: 0.88))
            .accessibilityLabel(featureText("Gefällt mir", "Like"))
            .accessibilityValue("\(vm.displayLikeCount(item, uid: user.uid))")

            RailButton(systemImage: "bubble.right.fill", tint: .white, count: item.commentCount) {
                vm.openComments(item)
            }

            if isOwn, case .video(let short) = item { VideoSaveButton(short: short) }

            ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/\(item.isVideo ? "video" : "post")/\(item.id)")!, message: Text("@\(item.authorUsername) · RideVerse")) {
                RailIcon(systemImage: "arrowshape.turn.up.right.fill", tint: .white, count: nil)
            }
            .simultaneousGesture(TapGesture().onEnded { vm.recordShare(item) })

            ItemMenu(
                isOwn: isOwn,
                canDelete: isOwn || user.role == .admin,
                canModerate: false,
                isModeratorHidden: item.isHiddenByModerator,
                onDelete: { Task { await vm.deleteItem(item, user: user) } },
                onModerate: { Task { await vm.setModeratorHidden(item, hidden: !item.isHiddenByModerator, user: user) } },
                onBlock: { Task { await vm.blockUser(item.authorUid, user: user) } },
                onReport: { Task { await vm.reportContent(item) } },
                onMore:{vm.setPreference(item,more:true)},
                onLess:{vm.setPreference(item,more:false)},
                onNotInterested: notInterestedAction,
                autoAdvance: $autoAdvance,
                onUseSound: useSoundAction,
                allowSoundReuse: ownAllowSoundReuse,
                onToggleSoundReuse: ownAllowSoundReuse.map { current in { Task {
                    if case .video(let short) = item { await vm.setAllowSoundReuse(short, allowed: !current) }
                } } },
                authorName: item.authorUsername
            ) {
                RailIcon(systemImage: "ellipsis", tint: .white, count: nil)
            }
        }
    }
}

// MARK: - Aktionsleiste

struct RailIcon: View {
    let systemImage: String
    let tint: Color
    let count: Int?

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(tint.opacity(0.92))
                .frame(width: 46, height: 46)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
            if let count {
                RollingCount(value: count)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
            }
        }
    }
}

struct RailButton: View {
    let systemImage: String
    let tint: Color
    let count: Int?
    let action: () -> Void

    var body: some View {
        Button(action: action) { RailIcon(systemImage: systemImage, tint: tint, count: count) }
            .buttonStyle(RVPressStyle(scale: 0.88))
    }
}

struct FollowPill: View {
    let following: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(following ? "Folge ich" : "Folgen")
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .fixedSize()
                .foregroundColor(following ? AppColor.textPrimary : AppColor.onBrand)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(following ? AnyShapeStyle(AppColor.surfaceElevated) : AnyShapeStyle(AppColor.brandGradient))
                .clipShape(Capsule())
        }
        .buttonStyle(RVPressStyle(scale: 0.92))
        .animation(RVMotion.settle, value: following)
    }
}

// MARK: - Video-Player

/// Eine Ebene, die nur einen AVPlayerLayer trägt.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var avLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Video im Originalformat (scharf, `resizeAspect`) vor einem LIVE verschwommenen Hintergrund: derselbe Player läuft
/// ein zweites Mal füllend (`resizeAspectFill`) unter einem Unschärfe-Effekt und passt sich dem Bild fortlaufend an.
/// So gibt es oben, unten und unter der Tab-Leiste keine schwarzen Ränder.
/// Weichgezeichnet werden nur die sichtbaren Ränder: Die Unschärfe wird für jedes Videobild neu gerechnet und kostet nach Fläche.
final class PlayerContainerView: UIView {
    let backdropView = PlayerLayerView()
    /// Rand oben/links und Rand unten/rechts. Solange noch kein Bild da ist, deckt der erste die ganze Fläche.
    private let leadingBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let trailingBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    /// So weit reicht die Unschärfe unter das scharfe Video, damit am Übergang keine Kante entsteht.
    private static let blurOverlap: CGFloat = 40
    /// true: kein mitlaufender Hintergrund; das Bild hinter dieser Ansicht (Vorschaubild) scheint durch.
    private(set) var stillBackdrop = false
    private let dimView = UIView()
    private let mainView = PlayerLayerView()
    /// Der scharfe Vordergrund-Layer (Seitenverhältnis bleibt erhalten).
    var playerLayer: AVPlayerLayer { mainView.avLayer }
    /// Der Hintergrund-Layer (füllt die Fläche, wird verwischt).
    var backdropLayer: AVPlayerLayer { backdropView.avLayer }
    let spinner = UIActivityIndicatorView(style: .large)
    let errorLabel = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        backdropLayer.videoGravity = .resizeAspectFill
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        for layerView in [backdropView, leadingBlur, trailingBlur, dimView, mainView] as [UIView] {
            layerView.frame = bounds
            addSubview(layerView)
        }
        for layerView in [backdropView, dimView, mainView] as [UIView] { layerView.autoresizingMask = [.flexibleWidth, .flexibleHeight] }
        spinner.color = .white
        errorLabel.textColor = .white
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.font = .preferredFont(forTextStyle: .callout)
        for child in [spinner, errorLabel] {
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
            NSLayoutConstraint.activate([
                child.centerXAnchor.constraint(equalTo: centerXAnchor),
                child.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }
        errorLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.85).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setStillBackdrop(_ still: Bool) {
        guard still != stillBackdrop else { return }
        stillBackdrop = still
        backdropLayer.player = still ? nil : playerLayer.player
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutBackdrop()
    }

    private func layoutBackdrop() {
        let video: CGRect = playerLayer.isReadyForDisplay ? playerLayer.videoRect : .zero
        let ready = video.width > 1 && video.height > 1
        // `resizeAspect` lässt entweder oben und unten oder links und rechts Rand.
        let first: CGFloat, second: CGFloat, stacked: Bool
        if ready {
            let vertical: CGFloat = bounds.height - video.height
            let horizontal: CGFloat = bounds.width - video.width
            stacked = vertical >= horizontal
            first = max(0, stacked ? video.minY : video.minX)
            second = max(0, stacked ? bounds.height - video.maxY : bounds.width - video.maxX)
        } else {
            stacked = true
            first = bounds.height
            second = 0
        }
        let overlap: CGFloat = ready ? Self.blurOverlap : 0
        let hasFirst = first > 0.5 && !stillBackdrop
        let hasSecond = second > 0.5 && !stillBackdrop
        if hasFirst {
            leadingBlur.frame = stacked ? CGRect(x: 0, y: 0, width: bounds.width, height: first + overlap)
                                        : CGRect(x: 0, y: 0, width: first + overlap, height: bounds.height)
        }
        if hasSecond {
            trailingBlur.frame = stacked ? CGRect(x: 0, y: bounds.height - second - overlap, width: bounds.width, height: second + overlap)
                                         : CGRect(x: bounds.width - second - overlap, y: 0, width: second + overlap, height: bounds.height)
        }
        leadingBlur.isHidden = !hasFirst
        trailingBlur.isHidden = !hasSecond
        // Füllt das Video alles aus, braucht es gar keinen Hintergrund.
        let needed = hasFirst || hasSecond
        backdropView.isHidden = !needed
        dimView.isHidden = !needed
    }
}

/// Endlos-Schleife ohne Bedienelemente (wie bei TikTok); spielt nur, solange [isActive] gilt.
struct ShortVideoPlayer: UIViewRepresentable {
    let url: URL
    let isActive: Bool
    /// Nur der Feed-Pager: Fortschritt/Spulen und Meldung am Videoende.
    var playback: VideoPlayback? = nil
    var onEnded: (() -> Void)? = nil
    /// Nur setzen, wenn hinter dem Player ein eigenes Hintergrundbild liegt.
    var stillBackdrop = false

    /// Wartende Nachbarseiten laden nur wenige Sekunden voraus; das laufende Video puffert, wie iOS es für richtig hält (0).
    private static let waitingBuffer: TimeInterval = 5

    /// Mehr Bildpunkte als das Display (mindestens Full HD) zu dekodieren, sieht man nicht.
    private static var maximumResolution: CGSize {
        let native = UIScreen.main.nativeBounds.size
        let side = max(1920, native.width, native.height)
        return CGSize(width: side, height: side)
    }

    final class Coordinator: NSObject {
        var player: AVPlayer?
        var currentURL: URL?
        var pauseObserver: NSObjectProtocol?
        var endObserver: NSObjectProtocol?
        var statusObserver: NSKeyValueObservation?
        var displayObserver: NSKeyValueObservation?
        var sizeObserver: NSKeyValueObservation?
        var isActive = false
        var isHolding = false
        var playback: VideoPlayback?
        var onEnded: (() -> Void)?

        @objc func handleFastForward(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                if isActive { isHolding = true; player?.rate = 2.0; playback?.isFast = true }
            case .ended, .cancelled, .failed:
                isHolding = false
                playback?.isFast = false
                if isActive { player?.rate = 1.0 } else { player?.pause() }
            default: break
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.pauseObserver = NotificationCenter.default.addObserver(
            forName: .ridiversePauseVideos,
            object: nil,
            queue: .main
        ) { [weak coordinator] _ in
            coordinator?.isActive = false
            coordinator?.playback?.wantsPlay = false
            coordinator?.player?.pause()
        }
        return coordinator
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .clear
        view.isOpaque = false
        // Videos retain their uploaded aspect ratio; landscape clips are letterboxed, not cropped.
        view.playerLayer.videoGravity = .resizeAspect
        let holdGesture = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleFastForward(_:)))
        holdGesture.minimumPressDuration = 0.25
        view.addGestureRecognizer(holdGesture)
        context.coordinator.playback = playback
        context.coordinator.onEnded = onEnded
        view.setStillBackdrop(stillBackdrop)
        attach(to: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        context.coordinator.isActive = isActive
        context.coordinator.onEnded = onEnded
        playback?.wantsPlay = isActive
        if context.coordinator.currentURL != url {
            attach(to: uiView, coordinator: context.coordinator)
        }
        uiView.setStillBackdrop(stillBackdrop)
        if let item = context.coordinator.player?.currentItem {
            let buffer: TimeInterval = isActive ? 0 : Self.waitingBuffer
            if item.preferredForwardBufferDuration != buffer { item.preferredForwardBufferDuration = buffer }
        }
        if isActive {
            // `play()` setzt das Tempo auf 1x zurück und liefe gegen das Spulen an.
            if !context.coordinator.isHolding && playback?.isScrubbing != true { context.coordinator.player?.play() }
        } else {
            context.coordinator.player?.pause()
        }
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.isActive = false
        coordinator.playback?.unbind()
        coordinator.statusObserver = nil
        coordinator.displayObserver = nil
        coordinator.sizeObserver = nil
        uiView.playerLayer.player = nil
        uiView.backdropLayer.player = nil
        if let pauseObserver = coordinator.pauseObserver {
            NotificationCenter.default.removeObserver(pauseObserver)
            coordinator.pauseObserver = nil
        }
        if let endObserver = coordinator.endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            coordinator.endObserver = nil
        }
    }

    private func attach(to view: PlayerContainerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        if let endObserver = coordinator.endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        let item = AVPlayerItem(url: url)
        item.preferredMaximumResolution = Self.maximumResolution
        item.preferredForwardBufferDuration = isActive ? 0 : Self.waitingBuffer
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .none
        coordinator.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak player, weak coordinator] _ in
            player?.seek(to: .zero)
            if coordinator?.isActive == true {
                player?.play()
                // Weiterwischen (falls eingeschaltet) entscheidet der Pager; sonst läuft die Schleife weiter.
                if coordinator?.playback?.isScrubbing != true { coordinator?.onEnded?() }
            }
        }
        coordinator.player = player
        coordinator.playback?.bind(player)
        coordinator.currentURL = url
        view.playerLayer.player = player
        view.backdropLayer.player = view.stillBackdrop ? nil : player
        view.setNeedsLayout()
        view.errorLabel.text = nil
        view.spinner.startAnimating()
        coordinator.statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak view] item, _ in
            DispatchQueue.main.async {
                if item.status == .readyToPlay {
                    // Fetch the first frame while the intro still covers the feed, without playing audio.
                    player.preroll(atRate:1) { success in
                        if success {Task { @MainActor in StartupReadiness.shared.ready=true }}
                    }
                }
                if item.status == .failed {
                    view?.spinner.stopAnimating()
                    view?.errorLabel.text = NSLocalizedString("video_playback_failed", comment: "Stream load failure")
                }
            }
        }
        coordinator.displayObserver = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak view] layer, _ in
            let ready = layer.isReadyForDisplay
            DispatchQueue.main.async {
                if ready { view?.spinner.stopAnimating() }
                view?.setNeedsLayout()
            }
        }
        // Erst mit der Videogröße steht fest, welche Ränder bleiben.
        coordinator.sizeObserver = item.observe(\.presentationSize, options: [.new]) { [weak view] _, _ in
            DispatchQueue.main.async { view?.setNeedsLayout() }
        }
    }
}

extension Notification.Name {
    static let ridiversePauseVideos = Notification.Name("ridiverse.pauseVideos")
}
