import Foundation

/// Firestore-Dokument: posts/{postId}. Spiegelt data/model/Post.kt.
struct Post: Identifiable, Equatable {
    var id: String
    var authorUid: String
    var authorUsername: String
    var authorAvatarUrl: String?
    var authorIsVerified: Bool
    var vehicleCategory: VehicleCategory
    var type: PostType
    var text: String
    var imageUrl: String?
    /// Mehrere Fotos zum Wischen; `imageUrl` bleibt das erste, damit ältere App-Versionen es weiter zeigen.
    var imageUrls: [String] = []
    var soundUrl: String?
    var soundTitle: String?
    var likeCount: Int
    var commentCount: Int
    var openReportCount: Int
    var likedUids: [String]
    var createdAtEpochMillis: Int64
    var isHiddenByModerator: Bool
    /// Vom Autor selbst angeheftet (wie TikTok/Instagram "Spotlight") – erscheint oben im eigenen Profil.
    var isSpotlight: Bool = false

    init(
        id: String = "",
        authorUid: String = "",
        authorUsername: String = "",
        authorAvatarUrl: String? = nil,
        authorIsVerified: Bool = false,
        vehicleCategory: VehicleCategory = .eScooter,
        type: PostType = .text,
        text: String = "",
        imageUrl: String? = nil,
        likeCount: Int = 0,
        commentCount: Int = 0,
        openReportCount: Int = 0,
        likedUids: [String] = [],
        createdAtEpochMillis: Int64 = 0,
        isHiddenByModerator: Bool = false,
        isSpotlight: Bool = false
    ) {
        self.id = id
        self.authorUid = authorUid
        self.authorUsername = authorUsername
        self.authorAvatarUrl = authorAvatarUrl
        self.authorIsVerified = authorIsVerified
        self.vehicleCategory = vehicleCategory
        self.type = type
        self.text = text
        self.imageUrl = imageUrl
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.openReportCount = openReportCount
        self.likedUids = likedUids
        self.createdAtEpochMillis = createdAtEpochMillis
        self.isHiddenByModerator = isHiddenByModerator
        self.isSpotlight = isSpotlight
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        self.authorUid = data["authorUid"] as? String ?? ""
        self.authorUsername = data["authorUsername"] as? String ?? ""
        self.authorAvatarUrl = data["authorAvatarUrl"] as? String
        self.authorIsVerified = data["authorIsVerified"] as? Bool ?? false
        self.vehicleCategory = VehicleCategory.decode(data)
        self.type = PostType(rawValue: data["type"] as? String ?? "") ?? .text
        self.text = data["text"] as? String ?? ""
        self.imageUrl = data["imageUrl"] as? String
        self.imageUrls = data["imageUrls"] as? [String] ?? []
        self.soundUrl = data["soundUrl"] as? String
        self.soundTitle = data["soundTitle"] as? String
        self.likeCount = (data["likeCount"] as? NSNumber)?.intValue ?? 0
        self.commentCount = (data["commentCount"] as? NSNumber)?.intValue ?? 0
        self.openReportCount = (data["openReportCount"] as? NSNumber)?.intValue ?? 0
        self.likedUids = data["likedUids"] as? [String] ?? []
        self.createdAtEpochMillis = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        self.isHiddenByModerator = data["isHiddenByModerator"] as? Bool ?? false
        self.isSpotlight = data["isSpotlight"] as? Bool ?? false
    }

    var asFirestoreData: [String: Any] {
        [
            "authorUid": authorUid,
            "authorUsername": authorUsername,
            "authorAvatarUrl": authorAvatarUrl ?? NSNull(),
            "authorIsVerified": authorIsVerified,
            "vehicleCategory": vehicleCategory.wireValue,
            "vehicleCategoryDetail": vehicleCategory.detailValue,
            "type": type.rawValue,
            "text": text,
            "imageUrl": imageUrl ?? NSNull(),
            "likeCount": likeCount,
            "commentCount": commentCount,
            "likedUids": likedUids,
            "createdAtEpochMillis": createdAtEpochMillis,
            "isHiddenByModerator": isHiddenByModerator,
            "isSpotlight": isSpotlight,
        ]
    }
}
