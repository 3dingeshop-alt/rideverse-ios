import Foundation

@MainActor final class RiderSuggestionsViewModel: ObservableObject {
    @Published var riders: [RiderSuggestion] = []
    @Published var presented = false
    @Published var followed: Set<String> = []
    @Published var pending: Set<String> = []
    @Published var message: String?
    private let repository = RiderSuggestionRepository()
    private let social = SocialRepository()
    private var uid: String?

    /// Entspricht der Frist des Servers; ältere Konten lösen gar keinen Aufruf aus.
    private static let newAccountMillis: Int64 = 14 * 86_400_000
    private static func key(_ uid: String) -> String { "rideverse.riderSuggestions.\(uid)" }

    func loadIfNeeded(user: User) async {
        guard !presented, !UserDefaults.standard.bool(forKey: Self.key(user.uid)),
              Int64(Date().timeIntervalSince1970 * 1000) - user.createdAtEpochMillis <= Self.newAccountMillis else { return }
        guard let loaded = try? await repository.load(), !loaded.isEmpty, !Task.isCancelled else { return }
        uid = user.uid
        riders = loaded
        followed = []
        message = nil
        presented = true
    }

    func follow(_ rider: RiderSuggestion) async {
        guard !followed.contains(rider.uid), !pending.contains(rider.uid) else { return }
        pending.insert(rider.uid)
        defer { pending.remove(rider.uid) }
        do {
            try await social.follow(targetUid: rider.uid)
            followed.insert(rider.uid)
            message = nil
            RVHaptic.light()
        } catch {
            message = featureText("Folgen hat nicht geklappt. Prüfe deine Verbindung.", "Could not follow. Check your connection.")
        }
    }

    /// Einmalig: egal ob über „Fertig“ oder durch Wegwischen geschlossen.
    func closed() {
        guard let uid else { return }
        self.uid = nil
        UserDefaults.standard.set(true, forKey: Self.key(uid))
        Task { try? await repository.dismiss() }
    }
}
