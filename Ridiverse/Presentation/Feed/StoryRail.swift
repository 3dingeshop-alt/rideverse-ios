import SwiftUI
import FirebaseAuth

@MainActor final class StoryStore: ObservableObject {
    @Published var stories: [RideStory] = []
    @Published var selected: RideStory?
    @Published var busy = false
    @Published var error: String?
    private let repository = StoryRepository()
    func refresh() async {
        do {
            let rows = try await repository.list()
            guard !Task.isCancelled else { return }
            stories = rows
            StorySeenStore.shared.update(rows)
        } catch { /* A temporary Story failure must not block the community feed. */ }
    }
    func delete(_ story: RideStory) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            try await repository.delete(story.id)
            stories.removeAll { $0.id == story.id }; selected = nil
        } catch { self.error = featureText("Löschen fehlgeschlagen.", "Could not delete story.") }
    }
    func report(_ story: RideStory, reason: String) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do { try await repository.report(story.id, reason: reason); selected = nil; await refresh() }
        catch { self.error = featureText("Melden fehlgeschlagen.", "Could not report story.") }
    }
    func advance(_ direction: Int) {
        // Abgelaufene Stories (24 h) werden übersprungen; am Ende schließt der Betrachter.
        let live = stories.filter { $0.expires > Date().timeIntervalSince1970 * 1000 }
        guard let id = selected?.id, let index = live.firstIndex(where: { $0.id == id }) else { selected = nil; return }
        let next = index + direction
        selected = live.indices.contains(next) ? live[next] : nil
    }
}

/// Story-Reihe im Postfach als hochkante Karten: zuerst „Deine Story“ (öffnet die Kamera, dort „Deine Story“ wählen),
/// danach die Storys der anderen (24 Stunden).
struct InboxStoryRow: View {
    @StateObject private var store = StoryStore()
    @StateObject private var feed = FeedViewModel()
    @EnvironmentObject private var auth: AuthViewModel
    @State private var creating = false
    @State private var choosing = false
    @State private var creatingVideo = false
    private let cardWidth = RVSpacing.xxxl * 3
    private let cardHeight = RVSpacing.xxxl * 5
    private var uid: String { Auth.auth().currentUser?.uid ?? "" }
    private var active: [RideStory] { store.stories.filter { $0.expires > Date().timeIntervalSince1970 * 1000 } }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button { choosing = true } label: {
                    card {
                        AppColor.surfaceElevated
                    } footer: {
                        VStack(spacing: RVSpacing.s) {
                            Image(systemName: "plus.circle.fill").font(.title).foregroundColor(AppColor.accent)
                            Text(featureText("Deine Story", "Your story")).font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .confirmationDialog(featureText("Deine Story", "Your story"), isPresented: $choosing, titleVisibility: .visible) {
                    Button(featureText("Kamera oder Foto", "Camera or photo")) { creating = true }
                    Button(featureText("Video (max. 15 Sek.)", "Video (max. 15 sec)")) { creatingVideo = true }
                    Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
                }
                .sheet(isPresented: $creatingVideo) {
                    StoryVideoSheet { Task { await store.refresh() } }
                }
                ForEach(active) { story in
                    Button { store.selected = story } label: {
                        card {
                            CachedAsyncImage(url: URL(string: story.image)) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { AppColor.surfaceElevated }
                            }
                            .overlay {
                                if story.video != nil { Image(systemName: "play.fill").font(.title3).foregroundColor(.white).shadow(radius: 3) }
                            }
                        } footer: {
                            VStack(spacing: RVSpacing.xs) {
                                AuthorAvatar(avatarUrl: story.avatar, username: story.name, size: 32, uid: story.uid)
                                Text(story.name).font(.caption2.weight(.semibold)).foregroundColor(.white).lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(story.name))
                }
            }
            .padding(.horizontal, RVSpacing.l)
            .padding(.vertical, RVSpacing.xs)
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { StorySeenStore.shared.rowFrame = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { StorySeenStore.shared.rowFrame = $0 }
        })
        .task(id: uid) {
            store.stories = []; store.selected = nil
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { break }
            }
        }
        .fullScreenCover(isPresented: $creating, onDismiss: { Task { await store.refresh() } }) {
            if let user = auth.currentUser { CreateFlowView(vm: feed, user: user) }
        }
        .fullScreenCover(item: $store.selected) { story in StoryViewer(story: story, uid: uid, store: store) }
        .alert(featureText("Story", "Story"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }

    /// Die leere Fläche bestimmt die Größe; das Bild liegt nur darauf und kann die Karte nicht verbreitern.
    private func card<Background: View, Footer: View>(@ViewBuilder _ background: () -> Background, @ViewBuilder footer: () -> Footer) -> some View {
        Color.clear
            .frame(width: cardWidth, height: cardHeight)
            .overlay { background() }
            .overlay(alignment: .bottom) { footer().padding(RVSpacing.s) }
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// V2-Story-Betrachter: Bild bzw. Video füllt den Schirm; der Balken läuft bei Bildern ~5 s, bei Videos so lange wie das
/// Video (mit Ton) und wechselt dann automatisch zur nächsten Story.
/// Gedrückt halten pausiert, Tippen links = zurück, rechts = weiter. Oben: Autor mit „Folgen“, Schließen; unten Melden/Löschen.
/// Stories verschwinden spätestens nach 24 Stunden (Server und Rail blenden sie anhand `expires` aus). Spiegel zu Android `StoryViewer.kt`.
private struct StoryViewer: View {
    let story: RideStory
    let uid: String
    @ObservedObject var store: StoryStore
    @State private var reveal = false
    @State private var progress: Double = 0
    @State private var paused = false
    @State private var following = false
    @StateObject private var video = StoryVideoController()
    private let duration: Double = 5

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !story.reported || reveal {
                ZStack {
                    CachedAsyncImage(url: URL(string: story.image)) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() }
                        else if phase.error != nil { Text(featureText("Bild konnte nicht geladen werden.", "Could not load image.")).foregroundStyle(.white) }
                        else { ProgressView().tint(.white) }
                    }
                    if story.video != nil { StoryVideoSurface(player: video.player).allowsHitTesting(false) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in paused = true }
                        .onEnded { value in
                            paused = false
                            // Kurzes Tippen: links = zurück, sonst weiter. Langes Halten pausiert nur.
                            if value.translation == .zero || (abs(value.translation.width) < 10 && abs(value.translation.height) < 10) {
                                if value.startLocation.x < UIScreen.main.bounds.width / 3 { store.advance(-1) } else { store.advance(1) }
                            }
                        }
                )
            } else {
                Button(featureText("Gemeldete Story anzeigen", "Show reported story")) { reveal = true }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.3))
                        Capsule().fill(Color.white).frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 3).padding(.horizontal, 12)
                HStack(spacing: 10) {
                    CachedAsyncImage(url: URL(string: story.avatar ?? story.image)) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Circle().fill(Color.gray.opacity(0.3)) }
                    }.frame(width: 34, height: 34).clipShape(Circle())
                    Text(story.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if story.uid != uid {
                        Button { toggleFollow() } label: {
                            Text(following ? featureText("Folge ich", "Following") : featureText("Folgen", "Follow"))
                                .font(.caption.weight(.bold))
                                .foregroundColor(following ? .white : AppColor.onBrand)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(following ? AnyShapeStyle(Color.white.opacity(0.18)) : AnyShapeStyle(AppColor.brandGradient), in: Capsule())
                        }
                    }
                    Spacer()
                    Button { store.selected = nil } label: { Image(systemName: "xmark").padding(8) }
                        .accessibilityLabel(featureText("Schließen", "Close"))
                }.padding(.horizontal, 12)
                Spacer()
                HStack {
                    Spacer()
                    if story.uid == uid { Button(role: .destructive) { Task { await store.delete(story) } } label: { Image(systemName: "trash").padding(10) }.disabled(store.busy) }
                    else {
                        Menu {
                            ForEach([featureText("Spam", "Spam"), featureText("Unangemessener Inhalt", "Inappropriate content"), featureText("Belästigung", "Harassment")], id: \.self) { reason in
                                Button(reason) { Task { await store.report(story, reason: reason) } }
                            }
                        } label: { Image(systemName: "flag").padding(10) }.disabled(store.busy || story.reported)
                    }
                }.padding(.horizontal, 12)
            }
            .padding(.top, 8).padding(.bottom, 8)
        }
        .foregroundStyle(.white)
        .task(id: story.id) {
            progress = 0; following = false; reveal = false; paused = false
            video.load(story.video, seconds: story.videoSeconds)
            StorySeenStore.shared.markSeen(story.id)
            if story.uid != uid, let value = try? await SocialRepository().isFollowing(targetUid: story.uid) { following = value }
            // Fortschritt läuft in 50-ms-Schritten, solange nicht pausiert und nicht verdeckt; am Ende zur nächsten Story.
            while !Task.isCancelled && progress < 1 {
                try? await Task.sleep(nanoseconds: 50_000_000)
                if Task.isCancelled { return }
                // Direkt abfragen: ein Environment-Wert wäre in dieser laufenden Schleife veraltet.
                let running = !paused && UIApplication.shared.applicationState == .active && (!story.reported || reveal)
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
        .onDisappear { video.stop() }
    }

    private func toggleFollow() {
        let was = following
        following.toggle()
        Task {
            do { if was { try await SocialRepository().unfollow(targetUid: story.uid) } else { try await SocialRepository().follow(targetUid: story.uid) } }
            catch { following = was }
        }
    }
}
