import Foundation
import FirebaseFirestore

/// Likes-Gesamtzähler je Autor: `userStats/{uid}.likesReceived` (Server pflegt ihn, Clients schreiben nie).
/// Einmaliges Lesen mit kurzem Zwischenspeicher je Nutzer, kein Listener (Vertrag V2-Umbau-Vertrag-Sponsoren.md §1.3).
actor UserStatsRepository {
    static let shared = UserStatsRepository()

    private static let cacheSeconds: TimeInterval = 300
    private var cache: [String: (at: Date, value: Int?)] = [:]

    /// Liefert den Serverwert oder `nil`, wenn das Dokument fehlt oder nicht gelesen werden konnte.
    /// Der Aufrufer bleibt dann bei der bisherigen, lokal berechneten Summe.
    func likesReceived(uid: String) async -> Int? {
        guard !uid.isEmpty else { return nil }
        if let hit = cache[uid], Date().timeIntervalSince(hit.at) < Self.cacheSeconds { return hit.value }
        do {
            let snapshot = try await Firestore.firestore().collection("userStats").document(uid).getDocument()
            guard snapshot.exists, let number = snapshot.data()?["likesReceived"] as? NSNumber else {
                cache[uid] = (Date(), nil)
                return nil
            }
            let value = max(0, number.intValue)
            cache[uid] = (Date(), value)
            return value
        } catch {
            // Fehler (offline, Regel noch nicht deployt) werden nicht zwischengespeichert.
            return nil
        }
    }
}
