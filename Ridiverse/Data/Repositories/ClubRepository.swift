import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

/// Clubs lesen (Firestore) und ändern (nur über Cloud Functions; der Server entscheidet über Rechte und Zähler).
final class ClubRepository {
    private var db: Firestore { Firestore.firestore() }
    private var functions: Functions { Functions.functions(region: "europe-west3") }
    var myUid: String? { Auth.auth().currentUser?.uid }

    // MARK: Lesen

    func popular(limit: Int = 30) async throws -> [Club] {
        try await clubs(db.collection("clubs").order(by: "memberCount", descending: true).limit(to: limit))
    }

    func newest(limit: Int = 30) async throws -> [Club] {
        try await clubs(db.collection("clubs").order(by: "createdAtEpochMillis", descending: true).limit(to: limit))
    }

    /// Suche nach Namen- oder Stadtanfang (Groß-/Kleinschreibung egal).
    func search(_ text: String) async throws -> [Club] {
        let needle = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return [] }
        async let byName = clubs(db.collection("clubs").order(by: "nameLower").start(at: [needle]).end(at: [needle + "\u{f8ff}"]).limit(to: 20))
        async let byCity = clubs(db.collection("clubs").order(by: "cityLower").start(at: [needle]).end(at: [needle + "\u{f8ff}"]).limit(to: 20))
        var seen = Set<String>()
        let (named, cityMatches) = try await (byName, byCity)
        return (named + cityMatches).filter { seen.insert($0.id).inserted }
    }

    func club(_ id: String) async throws -> Club? {
        let snapshot = try await db.collection("clubs").document(id).getDocument()
        return snapshot.data().flatMap { Club(id: id, data: $0) }
    }

    /// Meine Mitgliedschaften (Club-ID → Rolle) und offenen Anfragen (Club-IDs).
    func mine() async throws -> (roles: [String: String], requested: Set<String>) {
        guard let uid = myUid else { return ([:], []) }
        async let memberships = db.collection("clubMembers").whereField("uid", isEqualTo: uid).getDocuments()
        async let requests = db.collection("clubRequests").whereField("uid", isEqualTo: uid).getDocuments()
        var roles: [String: String] = [:]
        for doc in try await memberships.documents {
            if let id = doc.data()["clubId"] as? String { roles[id] = doc.data()["role"] as? String ?? "MEMBER" }
        }
        let asked = Set(try await requests.documents.compactMap { $0.data()["clubId"] as? String })
        return (roles, asked)
    }

    func members(of clubId: String) async throws -> [ClubMember] {
        let docs = try await db.collection("clubMembers").whereField("clubId", isEqualTo: clubId).getDocuments().documents
        return docs.compactMap { ClubMember(data: $0.data()) }.sorted { ($0.isOwner ? 0 : 1, $0.joinedAt) < ($1.isOwner ? 0 : 1, $1.joinedAt) }
    }

    /// Offene Anfragen eines Clubs (nur der Gründer darf sie lesen).
    func requests(for clubId: String, ownerUid: String) async throws -> [ClubMember] {
        let docs = try await db.collection("clubRequests").whereField("clubId", isEqualTo: clubId).whereField("ownerUid", isEqualTo: ownerUid).getDocuments().documents
        return docs.compactMap { ClubMember(data: $0.data()) }
    }

    private func clubs(_ query: Query) async throws -> [Club] {
        try await query.getDocuments().documents.compactMap { Club(id: $0.documentID, data: $0.data()) }
    }

    // MARK: Ändern (Server)

    func create(name: String, description: String, city: String, joinPolicy: Club.JoinPolicy) async throws -> String {
        let result = try await functions.httpsCallable("createClub").call(["name": name, "description": description, "city": city, "joinPolicy": joinPolicy.rawValue])
        return (result.data as? [String: Any])?["id"] as? String ?? ""
    }

    /// `member` (sofort beigetreten) oder `requested` (Anfrage an den Gründer).
    func join(_ clubId: String) async throws -> String {
        let result = try await functions.httpsCallable("joinClub").call(["clubId": clubId])
        return (result.data as? [String: Any])?["status"] as? String ?? "member"
    }

    func cancelRequest(_ clubId: String) async throws { _ = try await functions.httpsCallable("cancelClubRequest").call(["clubId": clubId]) }
    func leave(_ clubId: String) async throws { _ = try await functions.httpsCallable("leaveClub").call(["clubId": clubId]) }
    func delete(_ clubId: String) async throws { _ = try await functions.httpsCallable("deleteClub").call(["clubId": clubId]) }
    func decide(_ clubId: String, uid: String, accept: Bool) async throws {
        _ = try await functions.httpsCallable("decideClubRequest").call(["clubId": clubId, "uid": uid, "accept": accept])
    }
    func remove(_ clubId: String, uid: String) async throws { _ = try await functions.httpsCallable("removeClubMember").call(["clubId": clubId, "uid": uid]) }
}

extension Error {
    /// Server-Meldungen (HttpsError) sind schon verständlich formuliert; sonst allgemeiner Text.
    var clubMessage: String {
        let nsError = self as NSError
        if nsError.domain == FunctionsErrorDomain, let text = nsError.userInfo[NSLocalizedDescriptionKey] as? String, !text.isEmpty { return text }
        return featureText("Das hat nicht geklappt. Prüfe deine Verbindung.", "That did not work. Check your connection.")
    }
}
