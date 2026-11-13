import Foundation

/// Ein gewünschter Like-Zustand, den der Server noch nicht bestätigt hat.
struct LikeIntent: Equatable {
    let collection: String
    let contentId: String
    let liked: Bool
    var key: String { LikeOutbox.key(collection, contentId) }
}

/// Merkt sich je Konto, welche Likes gesetzt oder entfernt wurden, solange der Server sie noch nicht bestätigt hat
/// (langsames Netz, kein Empfang, App geschlossen). Gespeichert wird nur der WUNSCH – Zähler und `likedUids` erzeugt
/// weiterhin ausschließlich der Server über `setFeedLike` (idempotent, daher gefahrlos wiederholbar).
/// Verhalten identisch zu Android `LikeOutbox`.
struct LikeOutbox {
    static let maxEntries = 200
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    static func key(_ collection: String, _ contentId: String) -> String { "\(collection)/\(contentId)" }
    static func encode(_ intent: LikeIntent) -> String { "\(intent.collection)|\(intent.contentId)|\(intent.liked ? 1 : 0)" }
    static func decode(_ raw: String) -> LikeIntent? {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, ["shorts", "posts"].contains(parts[0]), !parts[1].isEmpty, ["0", "1"].contains(parts[2]) else { return nil }
        return LikeIntent(collection: parts[0], contentId: parts[1], liked: parts[2] == "1")
    }

    private func prefKey(_ uid: String) -> String { "like_outbox_\(uid)" }
    private func stored(_ uid: String) -> [String] { defaults.stringArray(forKey: prefKey(uid)) ?? [] }

    func pending(uid: String) -> [LikeIntent] { stored(uid).compactMap(Self.decode) }

    /// Trägt den Wunsch ein und ersetzt einen älteren Wunsch für denselben Inhalt.
    func put(uid: String, _ intent: LikeIntent) {
        let kept = stored(uid).filter { Self.decode($0)?.key != intent.key }
        defaults.set(Array(kept.suffix(Self.maxEntries - 1)) + [Self.encode(intent)], forKey: prefKey(uid))
    }

    /// Entfernt den Wunsch nur, wenn er noch dem bestätigten Zustand entspricht (ein neuerer Tipp bleibt erhalten).
    func remove(uid: String, _ intent: LikeIntent) {
        defaults.set(stored(uid).filter { $0 != Self.encode(intent) }, forKey: prefKey(uid))
    }

    /// Entfernt jeden Wunsch für diesen Inhalt (der Server hat endgültig abgelehnt).
    func removeAll(uid: String, key: String) {
        defaults.set(stored(uid).filter { Self.decode($0)?.key != key }, forKey: prefKey(uid))
    }
}
