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
    let logoUrl: String?
    let coverUrl: String?
    let postCount: Int
    let vehicleCount: Int
    /// Punkte zeigen, wie aktiv der Club ist (nur Anzeige).
    var points: Int { memberCount * 10 + postCount * 5 + vehicleCount * 5 }

    init?(id: String, data: [String: Any]) {
        guard let name = data["name"] as? String, !name.isEmpty, (data["status"] as? String ?? "ACTIVE") == "ACTIVE" else { return nil }
        self.id = id; self.name = name
        description = data["description"] as? String ?? ""
        city = data["city"] as? String ?? ""
        joinPolicy = JoinPolicy(rawValue: data["joinPolicy"] as? String ?? "") ?? .open
        ownerUid = data["ownerUid"] as? String ?? ""
        memberCount = (data["memberCount"] as? NSNumber)?.intValue ?? 0
        createdAt = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        logoUrl = data["logoUrl"] as? String
        coverUrl = data["coverUrl"] as? String
        postCount = max(0, (data["postCount"] as? NSNumber)?.intValue ?? 0)
        vehicleCount = max(0, (data["vehicleCount"] as? NSNumber)?.intValue ?? 0)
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
    let avatarUrl: String?
    var isOwner: Bool { role == "OWNER" }
    var title: String { displayName.isEmpty ? username : displayName }

    init?(data: [String: Any]) {
        guard let uid = data["uid"] as? String else { return nil }
        self.uid = uid
        role = data["role"] as? String ?? "MEMBER"
        username = data["username"] as? String ?? ""
        displayName = data["displayName"] as? String ?? ""
        avatarUrl = data["avatarUrl"] as? String
        joinedAt = (data["joinedAtEpochMillis"] as? NSNumber)?.int64Value ?? (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }
}

/// Beitrag im Club (mit Bild erscheint er auch in der Galerie). Geschrieben nur vom Server (`club-content.js`).
struct ClubPost: Identifiable, Hashable {
    let id: String
    let authorUid: String
    let authorUsername: String
    let authorName: String
    let authorAvatarUrl: String?
    let text: String
    let imageUrl: String?
    let createdAt: Int64

    init?(id: String, data: [String: Any]) {
        guard let authorUid = data["authorUid"] as? String else { return nil }
        self.id = id; self.authorUid = authorUid
        authorUsername = data["authorUsername"] as? String ?? ""
        let display = data["authorDisplayName"] as? String ?? ""
        authorName = display.isEmpty ? authorUsername : display
        authorAvatarUrl = data["authorAvatarUrl"] as? String
        text = data["text"] as? String ?? ""
        imageUrl = data["imageUrl"] as? String
        createdAt = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }
}

/// Fahrzeug in der Club-Garage. Nur was ein Mitglied hier selbst einstellt, ist sichtbar – die private Garage bleibt privat.
struct ClubVehicle: Identifiable, Hashable {
    let id: String
    let ownerUid: String
    let ownerName: String
    let name: String
    let year: Int?
    let imageUrl: String?
    let createdAt: Int64

    init?(id: String, data: [String: Any]) {
        guard let ownerUid = data["ownerUid"] as? String, let name = data["name"] as? String else { return nil }
        self.id = id; self.ownerUid = ownerUid; self.name = name
        ownerName = data["ownerName"] as? String ?? ""
        year = (data["year"] as? NSNumber)?.intValue
        imageUrl = data["imageUrl"] as? String
        createdAt = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }
}
