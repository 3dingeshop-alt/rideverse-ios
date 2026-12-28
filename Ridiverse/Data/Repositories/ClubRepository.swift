import Foundation
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import FirebaseStorage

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

    /// Mehrere Clubs gleichzeitig laden; gelöschte und nicht erreichbare fehlen in der Antwort. Reihenfolge wie `ids`.
    func clubs(ids: [String]) async -> [Club] {
        var found: [String: Club] = [:]
        await withTaskGroup(of: Club?.self) { group in
            for id in ids.prefix(60) { group.addTask { try? await self.club(id) } }
            for await club in group { if let club { found[club.id] = club } }
        }
        return ids.compactMap { found[$0] }
    }

    /// Meine Mitgliedschaften (Club-ID → Rolle) und offenen Anfragen (Club-IDs).
    func mine() async throws -> (roles: [String: String], requested: Set<String>) {
        guard let uid = myUid else { return ([:], []) }
        async let memberships = db.collection("clubMembers").whereField("uid", isEqualTo: uid).getDocuments()
        async let requests = db.collection("clubRequests").whereField("uid", isEqualTo: uid).getDocuments()
        var roles: [String: String] = [:]
        let mine = try await memberships
        // Ohne Netz und ohne gespeicherten Stand ist „kein Mitglied“ nicht bekannt – sonst stünde überall „Beitreten“.
        if mine.documents.isEmpty && mine.metadata.isFromCache { throw URLError(.notConnectedToInternet) }
        for doc in mine.documents {
            if let id = doc.data()["clubId"] as? String { roles[id] = doc.data()["role"] as? String ?? "MEMBER" }
        }
        let asked = Set(try await requests.documents.compactMap { $0.data()["clubId"] as? String })
        return (roles, asked)
    }

    func members(of clubId: String) async throws -> [ClubMember] {
        let docs = try await documents(db.collection("clubMembers").whereField("clubId", isEqualTo: clubId))
        return docs.compactMap { ClubMember(data: $0.data()) }.sorted { ($0.isOwner ? 0 : 1, $0.joinedAt) < ($1.isOwner ? 0 : 1, $1.joinedAt) }
    }

    /// Offene Anfragen eines Clubs (nur der Gründer darf sie lesen).
    func requests(for clubId: String, ownerUid: String) async throws -> [ClubMember] {
        let docs = try await db.collection("clubRequests").whereField("clubId", isEqualTo: clubId).whereField("ownerUid", isEqualTo: ownerUid).getDocuments().documents
        return docs.compactMap { ClubMember(data: $0.data()) }
    }

    // MARK: Inhalte

    func posts(of clubId: String) async throws -> [ClubPost] {
        let docs = try await db.collection("clubPosts").whereField("clubId", isEqualTo: clubId).getDocuments().documents
        return docs.filter { $0.data()["isHiddenByModerator"] as? Bool != true }.compactMap { ClubPost(id: $0.documentID, data: $0.data()) }.sorted { $0.createdAt > $1.createdAt }
    }

    func vehicles(of clubId: String) async throws -> [ClubVehicle] {
        let docs = try await db.collection("clubVehicles").whereField("clubId", isEqualTo: clubId).getDocuments().documents
        return docs.compactMap { ClubVehicle(id: $0.documentID, data: $0.data()) }.sorted { $0.createdAt > $1.createdAt }
    }

    /// Lädt ein Bild in den eigenen Club-Ordner und liefert die Adresse (der Server prüft den Ordner).
    func upload(_ image: UIImage, maxSide: CGFloat = 1600) async throws -> String {
        guard let uid = myUid else { throw URLError(.userAuthenticationRequired) }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        let ref = Storage.storage().reference().child("clubMedia/\(uid)/\(UUID().uuidString).jpg")
        let metadata = StorageMetadata(); metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(jpeg, metadata: metadata)
        return try await ref.downloadURL().absoluteString
    }

    func createPost(_ clubId: String, text: String, imageUrl: String?) async throws {
        _ = try await functions.httpsCallable("createClubPost").call(["clubId": clubId, "text": text, "imageUrl": imageUrl ?? ""])
    }
    func deletePost(_ id: String) async throws { _ = try await functions.httpsCallable("deleteClubPost").call(["postId": id]) }
    func addVehicle(_ clubId: String, name: String, year: Int?, imageUrl: String?) async throws {
        var data: [String: Any] = ["clubId": clubId, "name": name, "imageUrl": imageUrl ?? ""]
        if let year { data["year"] = year }
        _ = try await functions.httpsCallable("addClubVehicle").call(data)
    }
    func removeVehicle(_ id: String) async throws { _ = try await functions.httpsCallable("removeClubVehicle").call(["vehicleId": id]) }
    func setImages(_ clubId: String, logoUrl: String? = nil, coverUrl: String? = nil) async throws {
        var data: [String: Any] = ["clubId": clubId]
        if let logoUrl { data["logoUrl"] = logoUrl }
        if let coverUrl { data["coverUrl"] = coverUrl }
        _ = try await functions.httpsCallable("setClubImages").call(data)
    }
    func report(type: String, id: String) async throws {
        _ = try await functions.httpsCallable("submitContentReport").call(["targetType": type, "targetId": id, "reason": "Club-Inhalt gemeldet"])
    }

    private func clubs(_ query: Query) async throws -> [Club] {
        try await documents(query).compactMap { Club(id: $0.documentID, data: $0.data()) }
    }

    /// Ohne Netz liefert Firestore den Gerätespeicher. Ist der leer, ist das ein Verbindungsfehler und keine leere Liste.
    private func documents(_ query: Query) async throws -> [QueryDocumentSnapshot] {
        let snapshot = try await query.getDocuments()
        if snapshot.documents.isEmpty && snapshot.metadata.isFromCache { throw URLError(.notConnectedToInternet) }
        return snapshot.documents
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
        // „INTERNAL“ und Zeitüberschreitungen sagen niemandem etwas; dafür gilt der allgemeine Text.
        let technical = [FunctionsErrorCode.internal.rawValue, FunctionsErrorCode.unavailable.rawValue, FunctionsErrorCode.deadlineExceeded.rawValue]
        if nsError.domain == FunctionsErrorDomain, !technical.contains(nsError.code),
           let text = nsError.userInfo[NSLocalizedDescriptionKey] as? String, !text.isEmpty {
            // Der Server schickt teils beide Sprachen als „Deutsch. / English.“
            let parts = text.components(separatedBy: ". / ")
            return parts.count == 2 ? featureText(parts[0] + ".", parts[1]) : text
        }
        return featureText("Das hat nicht geklappt. Prüfe deine Verbindung.", "That did not work. Check your connection.")
    }
}
