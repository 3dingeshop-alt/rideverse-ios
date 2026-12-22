import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

/// Folgen/Entfolgen (users/{uid}/followers|following + Zähler) und Nutzer blockieren
/// (/blockedUsers) – alles direkt über das Firebase SDK, ohne Cloud Functions.
final class SocialRepository {
    private var db: Firestore { Firestore.firestore() }
    private var myUid: String? { Auth.auth().currentUser?.uid }

    // MARK: - Folgen

    func follow(targetUid: String) async throws {
        guard let me = myUid, me != targetUid else { return }
        let followerDoc = db.collection("users").document(targetUid).collection("followers").document(me)
        let followingDoc = db.collection("users").document(me).collection("following").document(targetUid)

        // Schon gefolgt? Dann Zähler nicht ein zweites Mal erhöhen.
        let alreadyFollowing = try await followerDoc.getDocument().exists
        if alreadyFollowing { return }

        let batch = db.batch()
        let now = Int64.nowMillis
        batch.setData(["createdAtEpochMillis": now], forDocument: followerDoc)
        batch.setData(["createdAtEpochMillis": now], forDocument: followingDoc)
        batch.updateData(["followerCount": FieldValue.increment(Int64(1))], forDocument: db.collection("users").document(targetUid))
        batch.updateData(["followingCount": FieldValue.increment(Int64(1))], forDocument: db.collection("users").document(me))
        try await batch.commit()
    }

    func unfollow(targetUid: String) async throws {
        guard let me = myUid else { return }
        let followerDoc = db.collection("users").document(targetUid).collection("followers").document(me)
        let followingDoc = db.collection("users").document(me).collection("following").document(targetUid)

        let alreadyFollowing = try await followerDoc.getDocument().exists
        if !alreadyFollowing { return }

        let batch = db.batch()
        batch.deleteDocument(followerDoc)
        batch.deleteDocument(followingDoc)
        batch.updateData(["followerCount": FieldValue.increment(Int64(-1))], forDocument: db.collection("users").document(targetUid))
        batch.updateData(["followingCount": FieldValue.increment(Int64(-1))], forDocument: db.collection("users").document(me))
        try await batch.commit()
    }

    func isFollowing(targetUid: String) async throws -> Bool {
        guard let me = myUid else { return false }
        return try await db.collection("users").document(targetUid).collection("followers").document(me).getDocument().exists
    }

    func getFollowingUids(source: FirestoreSource = .default) async throws -> Set<String> {
        guard let me = myUid else { return [] }
        let docs = try await db.collection("users").document(me).collection("following").getDocuments(source: source).documents
        return Set(docs.map { $0.documentID })
    }

    func getFollowingUids(of uid: String) async throws -> [String] {
        try await db.collection("users").document(uid).collection("following").getDocuments().documents.map(\.documentID)
    }

    func getFollowerUids(of uid: String) async throws -> [String] {
        try await db.collection("users").document(uid).collection("followers").getDocuments().documents.map(\.documentID)
    }

    // MARK: - Blockieren

    private func blockDocId(_ me: String, _ other: String) -> String { "\(me)_\(other)" }

    func blockUser(blockedUid: String) async throws {
        guard let me = myUid, me != blockedUid else { return }
        let result=try await Functions.functions(region:"europe-west3").httpsCallable("getModerationAssistantProfile").call(["targetUid":blockedUid]).data as? [String:Any]
        guard result?["officialAccount"] as? Bool != true,result?["systemAccount"] as? Bool != true else {
            throw NSError(domain:"RideVerse",code:403,userInfo:[NSLocalizedDescriptionKey:featureText("Dieses offizielle Systemkonto kann nicht blockiert werden.","This official system account cannot be blocked.")])
        }
        try await db.collection("blockedUsers").document(blockDocId(me, blockedUid)).setData([
            "currentUserId": me,
            "blockedUserId": blockedUid,
            "createdAtEpochMillis": Int64.nowMillis,
        ])
    }

    func unblockUser(blockedUid: String) async throws {
        guard let me = myUid else { return }
        try await db.collection("blockedUsers").document(blockDocId(me, blockedUid)).delete()
    }

    func getBlockedUids(source: FirestoreSource = .default) async throws -> Set<String> {
        guard let me = myUid else { return [] }
        let docs = try await db.collection("blockedUsers").whereField("currentUserId", isEqualTo: me).getDocuments(source: source).documents
        return Set(docs.compactMap { $0.data()["blockedUserId"] as? String })
    }
}
