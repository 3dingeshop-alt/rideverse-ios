import SwiftUI
import PhotosUI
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
        } catch { /* A temporary Story failure must not block the community feed. */ }
    }
    func publish(_ item: PhotosPickerItem) async {
        guard !busy, let expectedUid = Auth.auth().currentUser?.uid else { return }; busy = true; defer { busy = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { throw StoryError.invalidImage }
            let scale = min(1, 1600 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            guard let jpeg = resized.jpegData(compressionQuality: 0.8), jpeg.count <= 4 * 1024 * 1024 else { throw StoryError.invalidImage }
            try await repository.publish(jpeg, expectedUid: expectedUid)
            await refresh()
        } catch { self.error = featureText("Story konnte nicht veröffentlicht werden. Prüfe die Verbindung und dein Tageslimit (10).", "Could not publish story. Check your connection and daily limit (10).") }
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
    private enum StoryError: Error { case invalidImage }
}

/// Meldet die Breite der „Deine Story“-Kachel an den Feed, damit die Zeile daneben mitwächst und nie darunter verschwindet.
struct StoryTileWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// „Deine Story“: kleine Glas-Kachel oben rechts im Feed (Spiegel zu Android `OwnStoryButton`).
/// Teilt sich den [StoryStore] mit [StoryRail], der dem Feed gehört.
/// Die Kachel passt sich dem Gerät an und wird nie abgeschnitten: Sie wächst mit dem Text, aber höchstens bis `maxWidth`
/// (der Feed übergibt [StoryTileLayout.maxTileWidth], 24 % der Bildschirmbreite; Android: `STORY_TILE_MAX_SCREEN_FRACTION`).
/// Dynamic Type ist bis `.xxxLarge` begrenzt. Passt „Deine Story“ nicht, steht „Story“ (`ViewThatFits`); beide Texte
/// sind `fixedSize`, werden also nie abgeschnitten. Das Symbol ist so groß wie die Kreise der Story-Leiste (RVSpacing.xxxl).
struct OwnStoryButton: View {
    @ObservedObject var store: StoryStore
    /// Textfarbe: über Videos hell (Medienfarbe), in der Beitragsliste folgt sie Hell/Dunkel.
    var ink: Color = AppColor.onMedia
    /// Höchstbreite der Kachel in pt (inkl. Innenabstand), vom Feed aus der Bildschirmbreite berechnet.
    var maxWidth: CGFloat = StoryTileLayout.minTileWidth
    @State private var image: PhotosPickerItem?
    var body: some View {
        let tileMax = max(StoryTileLayout.minTileWidth, maxWidth)
        let labelMax = StoryTileLayout.labelMaxWidth(tileMaxWidth: tileMax, horizontalPadding: RVSpacing.s)
        PhotosPicker(selection: $image, matching: .images) {
            VStack(spacing: RVSpacing.xs / 2) {
                ZStack {
                    if store.busy { ProgressView().tint(ink) } else { Image(systemName: "plus").font(.title3) }
                }.frame(height: RVSpacing.xxxl)
                ViewThatFits(in: .horizontal) {
                    Text(featureText("Deine Story", "Your story")).font(.caption2).fixedSize(horizontal: true, vertical: false)
                    Text(featureText("Story", "Story")).font(.caption2).fixedSize(horizontal: true, vertical: false)
                }
                .frame(maxWidth: labelMax)
            }
            .foregroundColor(ink)
            .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.s - RVSpacing.xs / 2)
            .frame(minWidth: StoryTileLayout.minTileWidth, maxWidth: tileMax)
            .background(ink.opacity(0.14), in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            .background(GeometryReader { proxy in Color.clear.preference(key: StoryTileWidthKey.self, value: proxy.size.width) })
        }
        .accessibilityLabel(Text(featureText("Deine Story", "Your story")))
        .disabled(store.busy)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onChange(of: image) { item in if let item { Task { await store.publish(item); image = nil } } }
    }
}

/// Zeigt die Storys anderer als kleine Kreise in einer Zeile neben der Fahrzeug-Auswahl; die eigene Kachel ist [OwnStoryButton].
/// Ohne Storys nimmt die Ansicht keinen Platz ein.
struct StoryRail: View {
    let uid: String
    @Binding var isShowing: Bool
    @ObservedObject var store: StoryStore
    private var active: [RideStory] { store.stories.filter { $0.expires > Date().timeIntervalSince1970 * 1000 } }
    var body: some View {
        Group {
            if active.isEmpty { Color.clear.frame(height: 0) }
            else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(active) { story in
                            Button { store.selected = story } label: {
                                CachedAsyncImage(url: URL(string: story.avatar ?? story.image)) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { Circle().fill(Color.gray.opacity(0.25)) }
                                }.frame(width: 34, height: 34).clipShape(Circle())
                                    .overlay(Circle().stroke(AppColor.accent, lineWidth: 1.5))
                            }.buttonStyle(.plain)
                            .accessibilityLabel(Text(story.name))
                        }
                    }.padding(.vertical, 2).padding(.horizontal, 2)
                }
            }
        }
        .task(id: uid) {
            store.stories = []; store.selected = nil
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { break }
            }
        }
        .onChange(of: store.selected?.id) { _ in isShowing = store.selected != nil }
        .onDisappear { isShowing = false }
        .fullScreenCover(item: $store.selected, onDismiss: { isShowing = false }) { story in
            StoryViewer(story: story, uid: uid, store: store)
        }
        .alert(featureText("Story", "Story"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}

/// V2-Story-Betrachter: Bild füllt den Schirm, ein Balken läuft ~5 s und wechselt dann automatisch zur nächsten Story.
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
    private let duration: Double = 5

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if !story.reported || reveal {
                CachedAsyncImage(url: URL(string: story.image)) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else if phase.error != nil { Text(featureText("Bild konnte nicht geladen werden.", "Could not load image.")).foregroundStyle(.white) }
                    else { ProgressView().tint(.white) }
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
            progress = 0; following = false
            if story.uid != uid, let value = try? await SocialRepository().isFollowing(targetUid: story.uid) { following = value }
            // Fortschritt läuft in 50-ms-Schritten, solange nicht pausiert und nicht verdeckt; am Ende zur nächsten Story.
            while !Task.isCancelled && progress < 1 {
                try? await Task.sleep(nanoseconds: 50_000_000)
                if Task.isCancelled { return }
                if !paused && (!story.reported || reveal) { progress = min(1, progress + 0.05 / duration) }
                // Nach 24 Stunden verschwindet die Story auch während der Anzeige.
                if story.expires / 1000 <= Date().timeIntervalSince1970 { store.selected = nil; return }
            }
            if !Task.isCancelled { store.advance(1) }
        }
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
