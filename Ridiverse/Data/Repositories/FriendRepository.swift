import Foundation
import FirebaseFunctions

/// Eine Person in der Freundesliste (Server: `listFriends`).
struct FriendPerson: Identifiable, Equatable {
    let uid: String
    let username: String
    let displayName: String
    let avatarUrl: String?
    var id: String { uid }
}

/// Freunde, eingehende und selbst gestellte Anfragen.
struct FriendOverview: Equatable {
    var friends: [FriendPerson] = []
    var incoming: [FriendPerson] = []
    var outgoing: [FriendPerson] = []
}

/// Zustand zwischen mir und einer anderen Person.
enum FriendState: String {
    case none = "NONE", requested = "REQUESTED", incoming = "INCOMING", friends = "FRIENDS"
}

/// Freundschaften mit Bestätigung. Alles entscheidet der Server (`friendships.js`): Anfrage senden, annehmen, ablehnen,
/// entfernen. Die App zeigt nur Zustand und Knöpfe – Standorte der Freunde-Karte sehen nur angenommene Freunde.
/// Spiegel zu Android `FriendApi`.
final class FriendRepository {
    static let shared = FriendRepository()
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    private func state(_ raw: Any?) -> FriendState { FriendState(rawValue: raw as? String ?? "") ?? .none }

    private func people(_ raw: Any?) -> [FriendPerson] {
        (raw as? [[String: Any]] ?? []).compactMap { row in
            guard let uid = row["uid"] as? String else { return nil }
            let avatar = (row["avatarUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return FriendPerson(uid: uid, username: row["username"] as? String ?? "", displayName: row["displayName"] as? String ?? "", avatarUrl: avatar)
        }
    }

    func overview() async throws -> FriendOverview {
        let result = try await call("listFriends")
        return FriendOverview(friends: people(result["friends"]), incoming: people(result["incoming"]), outgoing: people(result["outgoing"]))
    }

    func status(uid: String) async throws -> FriendState { state(try await call("getFriendStatus", ["uid": uid])["status"]) }
    func request(uid: String) async throws -> FriendState { state(try await call("sendFriendRequest", ["uid": uid])["status"]) }
    func respond(uid: String, accept: Bool) async throws -> FriendState { state(try await call("respondFriendRequest", ["uid": uid, "accept": accept])["status"]) }
    func remove(uid: String) async throws -> FriendState { state(try await call("removeFriend", ["uid": uid])["status"]) }
}
