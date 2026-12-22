import Foundation

/// Firestore-Dokument: shorts/{id}/comments/{id} ODER posts/{id}/comments/{id}.
struct Comment: Identifiable, Equatable {
    var id: String = ""
    var parentId: String = ""
    var authorUid: String = ""
    var authorUsername: String = ""
    var authorAvatarUrl: String? = nil
    var authorIsVerified: Bool = false
    var text: String = ""
    var stickerId: String? = nil
    var createdAtEpochMillis: Int64 = 0
    var editedAtEpochMillis: Int64? = nil
    var heartedByAuthor: Bool = false
    var isHiddenByModerator: Bool = false
    /// Antwort: ID des Hauptkommentars (Antworten werden auf eine Ebene zusammengefasst) und Name der angesprochenen Person.
    var parentCommentId: String? = nil
    var replyToUsername: String? = nil
    /// Nur vom Server gepflegt (`setCommentLike`); Clients schreiben beide Felder nie.
    var likeCount: Int = 0
    var likedUids: [String] = []
    /// Nur auf diesem Gerät: Der eigene Kommentar erscheint sofort und wird im Hintergrund gesendet.
    var delivery: Delivery = .sent

    enum Delivery: Equatable { case sending, sent, failed }

    init(
        id: String = "",
        parentId: String = "",
        authorUid: String = "",
        authorUsername: String = "",
        authorAvatarUrl: String? = nil,
        authorIsVerified: Bool = false,
        text: String = "",
        createdAtEpochMillis: Int64 = 0
    ) {
        self.id = id
        self.parentId = parentId
        self.authorUid = authorUid
        self.authorUsername = authorUsername
        self.authorAvatarUrl = authorAvatarUrl
        self.authorIsVerified = authorIsVerified
        self.text = text
        self.createdAtEpochMillis = createdAtEpochMillis
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        self.parentId = data.string("parentId")
        self.authorUid = data.string("authorUid")
        self.authorUsername = data.string("authorUsername")
        self.authorAvatarUrl = data.str("authorAvatarUrl")
        self.authorIsVerified = data.bool("authorIsVerified")
        self.text = data.string("text")
        self.stickerId = data.str("stickerId")
        self.createdAtEpochMillis = data.int64("createdAtEpochMillis")
        self.editedAtEpochMillis = data.optInt64("editedAtEpochMillis")
        self.heartedByAuthor = data.bool("heartedByAuthor")
        self.isHiddenByModerator = data.bool("isHiddenByModerator")
        self.parentCommentId = data.str("parentCommentId")
        self.replyToUsername = data.str("replyToUsername")
        self.likeCount = data.int("likeCount")
        self.likedUids = data.strings("likedUids")
    }

    var asFirestoreData: [String: Any] {
        var data: [String: Any] = [
            "parentId": parentId,
            "authorUid": authorUid,
            "authorUsername": authorUsername,
            "authorAvatarUrl": authorAvatarUrl ?? NSNull(),
            "authorIsVerified": authorIsVerified,
            "text": text,
            "createdAtEpochMillis": createdAtEpochMillis,
            "heartedByAuthor": false,
        ]
        if let parentCommentId, !parentCommentId.isEmpty { data["parentCommentId"] = parentCommentId }
        if let replyToUsername, !replyToUsername.isEmpty { data["replyToUsername"] = replyToUsername }
        return data
    }
}
