import SwiftUI
import FirebaseAuth

/// Merkt sich auf diesem Gerät, welche Storys angesehen wurden. Die Zahl am Nachrichten-Knopf zählt
/// Personen mit neuer Story – ohne Mitteilung.
@MainActor final class StorySeenStore: ObservableObject {
    static let shared = StorySeenStore()
    /// Personen mit mindestens einer noch nicht angesehenen Story.
    @Published private(set) var unseen = 0
    /// Lage der Story-Reihe auf dem Bildschirm, für die einmalige Einführung.
    @Published var rowFrame: CGRect = .zero
    private var latest: [RideStory] = []
    private let repository = StoryRepository()

    private var uid: String { Auth.auth().currentUser?.uid ?? "" }
    private var key: String { "rideverse.stories.seen.\(uid)" }
    private var seen: Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }

    func refresh() async {
        guard !uid.isEmpty, let rows = try? await repository.list() else { return }
        update(rows)
    }
    func update(_ rows: [RideStory]) {
        latest = rows
        // Nur noch vorhandene Storys merken, damit die Liste nicht endlos wächst.
        UserDefaults.standard.set(Array(seen.intersection(rows.map(\.id))), forKey: key)
        count()
    }
    func markSeen(_ id: String) {
        UserDefaults.standard.set(Array(seen.union([id])), forKey: key)
        count()
    }
    func isSeen(_ id: String) -> Bool { seen.contains(id) }
    private func count() {
        let known = seen, now = Date().timeIntervalSince1970 * 1000
        unseen = Set(latest.filter { $0.uid != uid && $0.expires > now && !known.contains($0.id) }.map(\.uid)).count
    }
}
