import SwiftUI

/// Hält die zuletzt gezeigte Story fest, damit der Schirm beim Schließen nicht leer aufblitzt.
struct StoryPlayerCover: View {
    let uid: String
    @ObservedObject var store: StoryStore
    @State private var last: RideStory?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let story = store.selected ?? last { StoryViewer(story: story, uid: uid, store: store) }
        }
        .onAppear { last = store.selected }
        .onChange(of: store.selected?.id) { _ in if let story = store.selected { last = story } }
    }
}

/// Story-Betrachter: Bilder laufen ~5 s, Videos so lange wie sie sind (mit Ton); danach geht es automatisch weiter.
/// Halten pausiert, Tippen links = zurück, sonst weiter, seitlich wischen = nächste Person, nach unten wischen = schließen.
/// Storys verschwinden spätestens nach 24 Stunden (Server und Reihe blenden sie anhand `expires` aus). Spiegel zu Android `StoryViewer.kt`.
private struct StoryViewer: View {
    let story: RideStory
    let uid: String
    @ObservedObject var store: StoryStore
    @State private var reveal = false
    @State private var progress: Double = 0
    @State private var paused = false
    /// `nil`, solange der Server den Folgen-Stand noch nicht genannt hat.
    @State private var following: Bool?
    @State private var pressStart: Date?
    @State private var dragDown: CGFloat = 0
    @StateObject private var video = StoryVideoController()
    @StateObject private var audience = StoryAudienceModel()
    @State private var showAudience = false
    private let duration: Double = 5
    /// Länger gedrückt heißt „anhalten“, nicht „weiter“.
    private let tapSeconds: TimeInterval = 0.35

    private var covered: Bool { story.reported && !reveal }

    var body: some View {
        ZStack {
            if covered {
                Button(featureText("Gemeldete Story anzeigen", "Show reported story")) { reveal = true }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                media
            }
            VStack(spacing: RVSpacing.s) {
                bars
                author
                Spacer()
                actions
            }
            .padding(.vertical, RVSpacing.s)
            .opacity(paused && dragDown == 0 ? 0.25 : 1)
            .animation(RVMotion.fade, value: paused)
        }
        .foregroundStyle(AppColor.onMedia)
        .offset(y: dragDown)
        .scaleEffect(1 - min(dragDown, 300) / 2400)
        .toast($store.error, isError: true)
        .task(id: story.uid) { await loadFollowing() }
        .task(id: story.id) { await play() }
        .task(id: story.id) { if !covered { await audience.open(story.id) } }
        .onChange(of: reveal) { shown in if shown { Task { await audience.open(story.id) } } }
        .sheet(isPresented: $showAudience) { StoryAudienceSheet(model: audience) }
        .onDisappear { video.stop() }
    }

    // MARK: - Inhalt und Gesten

    private var media: some View {
        GeometryReader { proxy in
            ZStack {
                CachedAsyncImage(url: URL(string: story.image)) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else if phase.error != nil { Text(featureText("Bild konnte nicht geladen werden.", "Could not load image.")) }
                    else { ProgressView().tint(AppColor.onMedia) }
                }
                if story.video != nil { StoryVideoSurface(player: video.player).allowsHitTesting(false) }
            }
            .id(story.id)
            .transition(.opacity)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if pressStart == nil { pressStart = Date() }
                        paused = true
                        if abs(value.translation.height) > abs(value.translation.width) { dragDown = max(0, value.translation.height) }
                    }
                    .onEnded { value in finish(value, width: proxy.size.width) }
            )
        }
    }

    private func finish(_ value: DragGesture.Value, width: CGFloat) {
        let held = Date().timeIntervalSince(pressStart ?? Date())
        let across = value.translation.width, down = value.translation.height
        pressStart = nil
        paused = false
        if down > 110 && down > abs(across) { store.selected = nil; return }
        withAnimation(RVMotion.settle) { dragDown = 0 }
        if abs(across) > 60 && abs(across) > abs(down) {
            store.skipPerson(across < 0 ? 1 : -1)
        } else if abs(across) < 10 && abs(down) < 10 && held < tapSeconds {
            store.advance(value.startLocation.x < width / 3 ? -1 : 1)
        }
    }

    // MARK: - Leisten

    /// Ein Balken je Story dieser Person.
    private var bars: some View {
        let position = store.position(of: story)
        return HStack(spacing: RVSpacing.xs) {
            ForEach(0..<position.count, id: \.self) { index in
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppColor.onMedia.opacity(0.3))
                        Capsule().fill(AppColor.onMedia).frame(width: proxy.size.width * filled(index, current: position.index))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, RVSpacing.m)
        .accessibilityHidden(true)
    }

    private func filled(_ index: Int, current: Int) -> CGFloat {
        if index == current { return CGFloat(progress) }
        return index < current ? 1 : 0
    }

    private var author: some View {
        HStack(spacing: RVSpacing.s) {
            AuthorAvatar(avatarUrl: story.avatar, username: story.name, size: 34, uid: story.uid)
            Text(story.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if story.uid != uid, let following {
                Button { toggleFollow(following) } label: {
                    Text(following ? featureText("Folge ich", "Following") : featureText("Folgen", "Follow"))
                        .font(.caption.weight(.bold))
                        .foregroundColor(following ? AppColor.onMedia : AppColor.onBrand)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.xs)
                        .background(following ? AnyShapeStyle(AppColor.onMedia.opacity(0.18)) : AnyShapeStyle(AppColor.brandGradient), in: Capsule())
                }
                .buttonStyle(RVPressStyle(scale: 0.92))
                .animation(RVMotion.settle, value: following)
            }
            Spacer()
            Button { store.selected = nil } label: { Image(systemName: "xmark").frame(width: 40, height: 40).contentShape(Rectangle()) }
                .accessibilityLabel(featureText("Schließen", "Close"))
        }
        .padding(.horizontal, RVSpacing.m)
    }

    private var actions: some View {
        HStack(spacing: RVSpacing.s) {
            if story.uid == uid { audienceButton } else { likeButton }
            Spacer()
            if story.uid == uid {
                Button { store.delete(story) } label: { Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(featureText("Story löschen", "Delete story"))
            } else {
                Menu {
                    ForEach([featureText("Spam", "Spam"), featureText("Unangemessener Inhalt", "Inappropriate content"), featureText("Belästigung", "Harassment")], id: \.self) { reason in
                        Button(reason) { store.report(story, reason: reason) }
                    }
                } label: { Image(systemName: "flag").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .disabled(story.reported)
                    .accessibilityLabel(featureText("Story melden", "Report story"))
            }
        }
        .padding(.horizontal, RVSpacing.m)
    }

    /// Eigene Story: Zahlen, Antippen zeigt die Namen.
    @ViewBuilder private var audienceButton: some View {
        if let views = audience.viewCount {
            Button { showAudience = true } label: {
                HStack(spacing: RVSpacing.m) {
                    Label("\(views)", systemImage: "eye.fill")
                    Label("\(audience.likeCount ?? 0)", systemImage: "heart.fill")
                    Image(systemName: "chevron.up").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .padding(.horizontal, RVSpacing.l).frame(height: 44)
                .background(AppColor.onMedia.opacity(0.18), in: Capsule())
            }
            .buttonStyle(RVPressStyle())
            .accessibilityLabel(featureText("\(views) Aufrufe, \(audience.likeCount ?? 0) Likes. Liste öffnen", "\(views) views, \(audience.likeCount ?? 0) likes. Open list"))
        }
    }

    @ViewBuilder private var likeButton: some View {
        if !covered, let likes = audience.likeCount {
            Button {
                RVHaptic.light()
                Task {
                    if await !audience.toggleLike() {
                        store.error = featureText("Das hat nicht geklappt. Bitte versuche es erneut.", "That did not work. Please try again.")
                    }
                }
            } label: {
                HStack(spacing: RVSpacing.s) {
                    Image(systemName: audience.liked ? "heart.fill" : "heart").font(.title2.weight(.semibold))
                        .foregroundColor(audience.liked ? AppColor.signal : AppColor.onMedia)
                        .scaleEffect(audience.liked ? 1.12 : 1)
                    if likes > 0 { Text("\(likes)").font(.subheadline.weight(.semibold).monospacedDigit()) }
                }
                .padding(.horizontal, RVSpacing.m).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle())
            .animation(RVMotion.settle, value: audience.liked)
            .accessibilityLabel(audience.liked ? featureText("Gefällt mir nicht mehr", "Unlike") : featureText("Gefällt mir", "Like"))
        }
    }

    // MARK: - Ablauf

    private func play() async {
        progress = 0; reveal = false; paused = false
        video.load(story.video, seconds: story.videoSeconds)
        StorySeenStore.shared.markSeen(story.id)
        // Fortschritt läuft in 50-ms-Schritten, solange nicht pausiert und nicht verdeckt; am Ende zur nächsten Story.
        while !Task.isCancelled && progress < 1 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if Task.isCancelled { return }
            // Direkt abfragen: ein Environment-Wert wäre in dieser laufenden Schleife veraltet.
            let running = !paused && !showAudience && UIApplication.shared.applicationState == .active && !covered && store.selected != nil
            if story.video != nil && !video.failed {
                // Lädt das Video noch, bleibt der Balken stehen.
                video.setPlaying(running)
                if running { progress = video.progress }
            } else if running {
                progress = min(1, progress + 0.05 / duration)
            }
            // Nach 24 Stunden verschwindet die Story auch während der Anzeige.
            if story.expires / 1000 <= Date().timeIntervalSince1970 { video.stop(); store.selected = nil; return }
        }
        if !Task.isCancelled { video.stop(); store.advance(1) }
    }

    private func loadFollowing() async {
        following = nil
        guard story.uid != uid else { return }
        let value = try? await SocialRepository().isFollowing(targetUid: story.uid)
        if !Task.isCancelled { following = value }
    }

    private func toggleFollow(_ was: Bool) {
        let target = story.uid
        following = !was
        RVHaptic.light()
        Task {
            do {
                if was { try await SocialRepository().unfollow(targetUid: target) } else { try await SocialRepository().follow(targetUid: target) }
            } catch {
                // Inzwischen kann schon die Story einer anderen Person laufen.
                if store.selected?.uid == target { following = was }
                store.error = featureText("Das hat nicht geklappt. Bitte versuche es erneut.", "That did not work. Please try again.")
            }
        }
    }
}
