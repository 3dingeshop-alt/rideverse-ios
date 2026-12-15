import Foundation

/// Club (Gründer, Mitglieder, Beitrittsart). Alle Werte und Zähler schreibt der Server (`functions/clubs.js`).
struct Club: Identifiable, Hashable {
    enum JoinPolicy: String { case open, request }
    let id: String
    let name: String
    let description: String
    let city: String
    let joinPolicy: JoinPolicy
    let ownerUid: String
    let memberCount: Int
    let createdAt: Int64

    init?(id: String, data: [String: Any]) {
        guard let name = data["name"] as? String, !name.isEmpty, (data["status"] as? String ?? "ACTIVE") == "ACTIVE" else { return nil }
        self.id = id; self.name = name
        description = data["description"] as? String ?? ""
        city = data["city"] as? String ?? ""
        joinPolicy = JoinPolicy(rawValue: data["joinPolicy"] as? String ?? "") ?? .open
        ownerUid = data["ownerUid"] as? String ?? ""
        memberCount = (data["memberCount"] as? NSNumber)?.intValue ?? 0
        createdAt = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }

    /// Anfangsbuchstaben für das Logo (ohne Bild): bis zu zwei Wörter.
    var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }
        return letters.joined().uppercased()
    }
}

struct ClubMember: Identifiable, Hashable {
    var id: String { uid }
    let uid: String
    let role: String
    let username: String
    let displayName: String
    let joinedAt: Int64
    var isOwner: Bool { role == "OWNER" }
    var title: String { displayName.isEmpty ? username : displayName }

    init?(data: [String: Any]) {
        guard let uid = data["uid"] as? String else { return nil }
        self.uid = uid
        role = data["role"] as? String ?? "MEMBER"
        username = data["username"] as? String ?? ""
        displayName = data["displayName"] as? String ?? ""
        joinedAt = (data["joinedAtEpochMillis"] as? NSNumber)?.int64Value ?? (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }
}
