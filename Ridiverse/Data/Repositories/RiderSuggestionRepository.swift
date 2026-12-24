import Foundation
import FirebaseFunctions

/// Ein vorgeschlagener Fahrer (Server: `getRiderSuggestions`).
struct RiderSuggestion: Identifiable, Equatable {
    let uid: String
    let username: String
    let displayName: String
    let avatarUrl: String?
    let vehicleCategory: VehicleCategory?
    var id: String { uid }
}

/// Fahrer-Vorschläge für neue Konten. Wer vorgeschlagen wird und ob überhaupt, entscheidet allein der Server.
final class RiderSuggestionRepository {
    private let functions = Functions.functions(region: "europe-west3")

    func load() async throws -> [RiderSuggestion] {
        let data = try await functions.httpsCallable("getRiderSuggestions").call().data as? [String: Any]
        return (data?["suggestions"] as? [[String: Any]] ?? []).compactMap { row in
            guard let uid = row["uid"] as? String else { return nil }
            return RiderSuggestion(uid: uid, username: row["username"] as? String ?? "", displayName: row["displayName"] as? String ?? "",
                                   avatarUrl: row["avatarUrl"] as? String,
                                   vehicleCategory: VehicleCategory(rawValue: row["vehicleCategory"] as? String ?? ""))
        }
    }

    func dismiss() async throws {
        _ = try await functions.httpsCallable("dismissRiderSuggestions").call()
    }
}
