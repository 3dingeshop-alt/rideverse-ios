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
        guard let id = selected?.id, let index = stories.firstIndex(where: { $0.id == id }) else { selected = nil; return }
        let next = index + direction
        selected = stories.indices.contains(next) ? stories[next] : nil
    }
    private enum StoryError: Error { case invalidImage }
}

struct StoryRail: View {
    let uid: String
    @Binding var isShowing: Bool
    @StateObject private var store = StoryStore()
    @State private var image: PhotosPickerItem?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                PhotosPicker(selection: $image, matching: .images) {
                    VStack(spacing: 3) {
                        ZStack {
                            Circle().fill(Color.gray.opacity(0.25))
                            if store.busy { ProgressView() } else { Image(systemName: "plus").font(.title3) }
                        }.frame(width: 42, height: 42)
                        Text(featureText("Deine Story", "Your story")).font(.caption2).lineLimit(1)
                    }.frame(width: 62)
                }.disabled(store.busy)
                ForEach(store.stories.filter { $0.expires > Date().timeIntervalSince1970 * 1000 }) { story in
                    Button { store.selected = story } label: {
                        VStack(spacing: 3) {
                            AsyncImage(url: URL(string: story.avatar ?? story.image)) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() }
                                else { Circle().fill(Color.gray.opacity(0.25)) }
                            }.frame(width: 42, height: 42).clipShape(Circle())
                            Text(story.name).font(.caption2).lineLimit(1)
                        }.frame(width: 62)
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 4)
        }
        .task(id: uid) {
            store.stories = []; store.selected = nil
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { break }
            }
        }
        .onChange(of: image) { item in if let item { Task { await store.publish(item); image = nil } } }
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

private struct StoryViewer: View {
    let story: RideStory
    let uid: String
    @ObservedObject var store: StoryStore
    @State private var reveal = false
    var body: some View {
        VStack {
            HStack {
                Text(story.name).font(.headline)
                Spacer()
                Button { store.selected = nil } label: { Image(systemName: "xmark").padding() }
                    .accessibilityLabel(featureText("Schließen", "Close"))
            }.padding(.horizontal)
            if !story.reported || reveal {
            AsyncImage(url: URL(string: story.image)) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else if phase.error != nil { Text(featureText("Bild konnte nicht geladen werden.", "Could not load image.")) }
                else { ProgressView() }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { Button(featureText("Gemeldete Story anzeigen", "Show reported story")) { reveal = true }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            HStack {
                Button(featureText("Zurück", "Previous")) { store.advance(-1) }
                Spacer()
                if story.uid == uid { Button(featureText("Löschen", "Delete"), role: .destructive) { Task { await store.delete(story) } }.disabled(store.busy) }
                else {
                    Menu(featureText("Melden", "Report")) {
                        ForEach([featureText("Spam", "Spam"), featureText("Unangemessener Inhalt", "Inappropriate content"), featureText("Belästigung", "Harassment")], id: \.self) { reason in
                            Button(reason) { Task { await store.report(story, reason: reason) } }
                        }
                    }.disabled(store.busy || story.reported)
                }
                Spacer()
                Button(featureText("Weiter", "Next")) { store.advance(1) }
            }.padding()
        }.foregroundStyle(.white).background(Color.black.ignoresSafeArea())
        .task(id: story.id) {
            let delay = max(0, story.expires / 1000 - Date().timeIntervalSince1970)
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)); store.selected = nil } catch { }
        }
    }
}
