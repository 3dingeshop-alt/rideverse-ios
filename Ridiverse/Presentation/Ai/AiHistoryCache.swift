import FirebaseAuth
import Foundation

/// Die Chat-Liste bleibt je Konto auf dem iPhone, damit der Verlauf sofort da ist; der Server aktualisiert sie im Hintergrund.
enum AiHistoryCache {
    private static var key: String? { Auth.auth().currentUser.map { "rideverse.ai.history.\($0.uid)" } }

    static func load() -> [AiChatSummary] {
        guard let key, let rows = UserDefaults.standard.array(forKey: key) as? [[String: String]] else { return [] }
        return rows.map { AiChatSummary(id: $0["id"] ?? "", title: $0["title"] ?? "", closed: $0["closed"] == "1") }
    }

    static func save(_ chats: [AiChatSummary]) {
        guard let key else { return }
        UserDefaults.standard.set(chats.map { ["id": $0.id, "title": $0.title, "closed": $0.closed ? "1" : "0"] }, forKey: key)
    }
}
