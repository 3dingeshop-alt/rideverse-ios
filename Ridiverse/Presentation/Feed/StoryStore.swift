import SwiftUI
import FirebaseFunctions

/// Alle laufenden Storys einer Person, älteste zuerst.
struct StoryGroup: Identifiable, Equatable {
    let uid: String
    let ids: [String]
    let name: String
    let avatar: String?
    let cover: String
    let hasVideo: Bool
    let unseen: Bool
    var id: String { uid }
}

@MainActor final class StoryStore: ObservableObject {
    @Published private(set) var stories: [RideStory] = []
    @Published var selected: RideStory?
    @Published private(set) var isLoading = true
    @Published var error: String?
    /// Reihenfolge des Betrachters. Sie steht ab dem Öffnen fest, auch wenn sich die Reihe durch „gesehen“ umsortiert.
    private var playlist: [String] = []
    private var removed = Set<String>()
    private let repository = StoryRepository()

    private var live: [RideStory] {
        let now = Date().timeIntervalSince1970 * 1000
        return stories.filter { $0.expires > now }
    }

    func reset() { stories = []; selected = nil; removed = []; isLoading = true }

    func refresh() async {
        do {
            let rows = try await repository.list()
            guard !Task.isCancelled else { return }
            stories = rows.filter { !removed.contains($0.id) }
            StorySeenStore.shared.update(rows)
        } catch { /* A temporary Story failure must not block the community feed. */ }
        isLoading = false
    }

    /// Eigene Story zuerst, dann Personen mit neuen Storys, dann schon gesehene.
    func groups(ownUid: String, isSeen: (String) -> Bool) -> [StoryGroup] {
        let byPerson = Dictionary(grouping: live, by: \.uid)
        let all = byPerson.compactMap { uid, rows -> (StoryGroup, Double)? in
            let sorted = rows.sorted { $0.expires < $1.expires }
            guard let last = sorted.last else { return nil }
            let cover = sorted.first(where: { !isSeen($0.id) && !$0.reported }) ?? last
            let group = StoryGroup(uid: uid, ids: sorted.map(\.id), name: last.name, avatar: last.avatar, cover: cover.reported ? "" : cover.image,
                                   hasVideo: cover.video != nil, unseen: sorted.contains { !isSeen($0.id) })
            return (group, last.expires)
        }
        func place(_ group: StoryGroup) -> Int { group.uid == ownUid ? 0 : (group.unseen ? 1 : 2) }
        return all.sorted { first, second in
            let a = place(first.0), b = place(second.0)
            return a == b ? first.1 > second.1 : a < b
        }.map { $0.0 }
    }

    /// Beginnt bei der ersten noch nicht gesehenen Story der Person.
    func open(_ group: StoryGroup, in groups: [StoryGroup], isSeen: (String) -> Bool) {
        playlist = groups.flatMap(\.ids)
        let start = group.ids.first(where: { !isSeen($0) }) ?? group.ids.first
        selected = stories.first { $0.id == start }
    }

    /// Storys derselben Person und die Stelle darin, für die Balken oben.
    func position(of story: RideStory) -> (index: Int, count: Int) {
        let own = playable().filter { $0.uid == story.uid }
        return (own.firstIndex { $0.id == story.id } ?? 0, max(1, own.count))
    }

    private func playable() -> [RideStory] {
        let byId = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return playlist.compactMap { byId[$0] }
    }

    /// Abgelaufene Storys werden übersprungen; am Ende schließt der Betrachter.
    func advance(_ direction: Int) {
        let list = playable()
        guard let id = selected?.id, let index = list.firstIndex(where: { $0.id == id }) else { selected = nil; return }
        let next = index + direction
        if next < 0 { return }
        selected = list.indices.contains(next) ? list[next] : nil
    }

    /// Wischen zur Seite: nächste bzw. vorige Person.
    func skipPerson(_ direction: Int) {
        let list = playable()
        guard let current = selected, let index = list.firstIndex(where: { $0.id == current.id }) else { selected = nil; return }
        if direction > 0 {
            selected = list[index...].first { $0.uid != current.uid }
        } else if let previous = list[..<index].last(where: { $0.uid != current.uid }) {
            selected = list.first { $0.uid == previous.uid }
        }
    }

    // MARK: - Wirkt sofort, der Server folgt

    func delete(_ story: RideStory) {
        guard let index = stories.firstIndex(where: { $0.id == story.id }) else { return }
        removed.insert(story.id)
        stories.remove(at: index)
        selected = nil
        Task {
            do { try await repository.delete(story.id) } catch {
                removed.remove(story.id)
                if !stories.contains(where: { $0.id == story.id }) { stories.insert(story, at: min(index, stories.count)) }
                self.error = featureText("Story konnte nicht gelöscht werden. Sie ist weiter sichtbar.", "Could not delete the story. It is still visible.")
            }
        }
    }

    func report(_ story: RideStory, reason: String) {
        setReported(story.id, true)
        selected = nil
        Task {
            do { try await repository.report(story.id, reason: reason) } catch {
                setReported(story.id, false)
                self.error = featureText("Die Meldung wurde nicht gesendet. Bitte versuche es erneut.", "The report was not sent. Please try again.")
            }
        }
    }

    private func setReported(_ id: String, _ value: Bool) {
        if let index = stories.firstIndex(where: { $0.id == id }) { stories[index].reported = value }
    }
}

/// Lädt eine Video-Story im Hintergrund hoch. Das Auswahlblatt schließt sofort; die Karte „Deine Story“ zeigt den Stand.
@MainActor final class StoryUploads: ObservableObject {
    static let shared = StoryUploads()
    enum Phase: Equatable { case idle, working, failed(String) }
    @Published private(set) var state: Phase = .idle
    /// Zählt fertige Uploads, damit die Reihe neu lädt.
    @Published private(set) var finished = 0

    var isBusy: Bool { state == .working }

    private struct Job { let source: URL; let start: Double; let uid: String }
    private var job: Job?
    private var background = UIBackgroundTaskIdentifier.invalid

    /// Übernimmt die Datei und räumt sie nach dem Upload bzw. Verwerfen weg.
    func start(source: URL, from start: Double, uid: String) {
        discard()
        job = Job(source: source, start: start, uid: uid)
        run()
    }

    func retry() {
        if case .failed = state { run() }
    }

    func discard() {
        guard state != .working else { return }
        if let job { try? FileManager.default.removeItem(at: job.source) }
        job = nil
        state = .idle
    }

    private func run() {
        guard let job, state != .working else { return }
        state = .working
        // Gibt dem Upload nach dem Verlassen der App noch etwas Zeit.
        background = UIApplication.shared.beginBackgroundTask(withName: "story-upload") { [weak self] in
            MainActor.assumeIsolated { self?.endBackground() }
        }
        Task {
            defer { endBackground() }
            do {
                let video = try await StoryVideoExport.video(from: job.source, start: job.start)
                defer { try? FileManager.default.removeItem(at: video) }
                let poster = try await StoryVideoExport.poster(of: video)
                try await StoryRepository().publishVideo(try Data(contentsOf: video), poster: poster, expectedUid: job.uid)
                state = .idle
                discard()
                finished += 1
                RVHaptic.success()
            } catch {
                state = .failed(message(for: error))
            }
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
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
