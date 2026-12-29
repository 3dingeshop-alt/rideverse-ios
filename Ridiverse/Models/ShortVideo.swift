import Foundation
import Combine

@MainActor
final class VideoUploadStatus: ObservableObject {
    static let shared = VideoUploadStatus()
    @Published var videos: [ShortVideo] = []
    func update(_ video: ShortVideo) {
        videos.removeAll { $0.id == video.id }
        videos.insert(video, at: 0)
    }
}

/// Firestore-Dokument: shorts/{shortId} — ein Video im "ScooterShorts"-Feed.
/// Spiegelt data/model/ShortVideo.kt.
struct ShortVideo: Identifiable, Equatable {
    static let freeMaxDurationSeconds = 30
    static let plusMaxDurationSeconds = 120

    var id: String
    var authorUid: String
    var authorUsername: String
    var authorAvatarUrl: String?
    var authorIsVerified: Bool
    var vehicleCategory: VehicleCategory
    var videoUrl: String
    var thumbnailUrl: String?
    var bunnyLibraryId: String?
    var bunnyVideoId: String?
    var caption: String
    var hashtags: [String]
    var durationSeconds: Int
    var likeCount: Int
    var commentCount: Int
    var openReportCount: Int
    var viewCount: Int64
    var likedUids: [String]
    var createdAtEpochMillis: Int64
    var isPlusOnlyLength: Bool
    var isHiddenByModerator: Bool
    /// Vom Autor selbst angeheftet (wie TikTok/Instagram "Spotlight") – erscheint oben im eigenen Profil.
    var isSpotlight: Bool
    var processingStatus: String
    /// Nur vom Server gesetzt (Sponsoren-Showcase): Werbevideo, im Feed als „Gesponsert“ kennzeichnen. Clients schreiben diese Felder nie.
    var isSponsored: Bool
    var sponsorName: String?
    var sponsorLinkUrl: String?
    /// Sound-Wiederverwendung (wie TikTok): ob andere den Originalton dieses Videos verwenden dürfen (Standard: ja),
    /// und – falls dieses Video selbst den Ton eines anderen Videos übernommen hat – dessen Quelle zur Anzeige.
    var allowSoundReuse: Bool
    var soundSourceVideoId: String?
    var soundSourceUid: String?
    var soundSourceUsername: String?
    /// Nur vom Server gesetzt: rückt das Video bis zu diesem Zeitpunkt etwas nach oben (`functions/feed-mix.js`).
    var mixUntilEpochMillis: Int64 = 0

    init(
        id: String = "",
        authorUid: String = "",
        authorUsername: String = "",
        authorAvatarUrl: String? = nil,
        authorIsVerified: Bool = false,
        vehicleCategory: VehicleCategory = .eScooter,
        videoUrl: String = "",
        thumbnailUrl: String? = nil,
        bunnyLibraryId: String? = nil,
        bunnyVideoId: String? = nil,
        caption: String = "",
        hashtags: [String] = [],
        durationSeconds: Int = 0,
        likeCount: Int = 0,
        commentCount: Int = 0,
        openReportCount: Int = 0,
        viewCount: Int64 = 0,
        likedUids: [String] = [],
        createdAtEpochMillis: Int64 = 0,
        isPlusOnlyLength: Bool = false,
        isHiddenByModerator: Bool = false,
        isSpotlight: Bool = false,
        processingStatus: String = "ready",
        isSponsored: Bool = false,
        sponsorName: String? = nil,
        sponsorLinkUrl: String? = nil,
        allowSoundReuse: Bool = true,
        soundSourceVideoId: String? = nil,
        soundSourceUid: String? = nil,
        soundSourceUsername: String? = nil
    ) {
        self.id = id
        self.authorUid = authorUid
        self.authorUsername = authorUsername
        self.authorAvatarUrl = authorAvatarUrl
        self.authorIsVerified = authorIsVerified
        self.vehicleCategory = vehicleCategory
        self.videoUrl = videoUrl
        self.thumbnailUrl = thumbnailUrl
        self.bunnyLibraryId = bunnyLibraryId
        self.bunnyVideoId = bunnyVideoId
        self.caption = caption
        self.hashtags = hashtags
        self.durationSeconds = durationSeconds
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.openReportCount = openReportCount
        self.viewCount = viewCount
        self.likedUids = likedUids
        self.createdAtEpochMillis = createdAtEpochMillis
        self.isPlusOnlyLength = isPlusOnlyLength
        self.isHiddenByModerator = isHiddenByModerator
        self.isSpotlight = isSpotlight
        self.processingStatus = processingStatus
        self.isSponsored = isSponsored
        self.sponsorName = sponsorName
        self.sponsorLinkUrl = sponsorLinkUrl
        self.allowSoundReuse = allowSoundReuse
        self.soundSourceVideoId = soundSourceVideoId
        self.soundSourceUid = soundSourceUid
        self.soundSourceUsername = soundSourceUsername
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        self.authorUid = data["authorUid"] as? String ?? ""
        self.authorUsername = data["authorUsername"] as? String ?? ""
        self.authorAvatarUrl = data["authorAvatarUrl"] as? String
        self.authorIsVerified = data["authorIsVerified"] as? Bool ?? false
        self.vehicleCategory = VehicleCategory.decode(data)
        self.videoUrl = data["videoUrl"] as? String ?? ""
        self.thumbnailUrl = VideoCover.address(thumbnail: data["thumbnailUrl"] as? String, video: data["videoUrl"] as? String ?? "")
        self.bunnyLibraryId = data["bunnyLibraryId"] as? String
        self.bunnyVideoId = data["bunnyVideoId"] as? String
        self.caption = data["caption"] as? String ?? ""
        self.hashtags = data["hashtags"] as? [String] ?? []
        self.durationSeconds = (data["durationSeconds"] as? NSNumber)?.intValue ?? 0
        self.likeCount = (data["likeCount"] as? NSNumber)?.intValue ?? 0
        self.commentCount = (data["commentCount"] as? NSNumber)?.intValue ?? 0
        self.openReportCount = (data["openReportCount"] as? NSNumber)?.intValue ?? 0
        self.viewCount = (data["viewCount"] as? NSNumber)?.int64Value ?? 0
        self.likedUids = data["likedUids"] as? [String] ?? []
        self.createdAtEpochMillis = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        self.isPlusOnlyLength = data["isPlusOnlyLength"] as? Bool ?? false
        self.isHiddenByModerator = data["isHiddenByModerator"] as? Bool ?? false
        self.isSpotlight = data["isSpotlight"] as? Bool ?? false
        self.processingStatus = data["processingStatus"] as? String ?? "ready"
        self.isSponsored = data["isSponsored"] as? Bool ?? false
        self.sponsorName = data["sponsorName"] as? String
        self.sponsorLinkUrl = data["sponsorLinkUrl"] as? String
        self.allowSoundReuse = data["allowSoundReuse"] as? Bool ?? true
        self.soundSourceVideoId = data["soundSourceVideoId"] as? String
        self.soundSourceUid = data["soundSourceUid"] as? String
        self.soundSourceUsername = data["soundSourceUsername"] as? String
        self.mixUntilEpochMillis = (data["mixUntilEpochMillis"] as? NSNumber)?.int64Value ?? 0
    }

    var asFirestoreData: [String: Any] {
        [
            "id": id,
            "authorUid": authorUid,
            "authorUsername": authorUsername,
            "authorAvatarUrl": authorAvatarUrl ?? NSNull(),
            "authorIsVerified": authorIsVerified,
            "vehicleCategory": vehicleCategory.wireValue,
            "vehicleCategoryDetail": vehicleCategory.detailValue,
            "videoUrl": videoUrl,
            "thumbnailUrl": thumbnailUrl ?? NSNull(),
            "bunnyLibraryId": bunnyLibraryId ?? NSNull(),
            "bunnyVideoId": bunnyVideoId ?? NSNull(),
            "caption": caption,
            "hashtags": hashtags,
            "durationSeconds": durationSeconds,
            "likeCount": likeCount,
            "commentCount": commentCount,
            "openReportCount": openReportCount,
            "viewCount": viewCount,
            "likedUids": likedUids,
            "createdAtEpochMillis": createdAtEpochMillis,
            "isPlusOnlyLength": isPlusOnlyLength,
            "isHiddenByModerator": isHiddenByModerator,
            "isSpotlight": isSpotlight,
            "processingStatus": processingStatus,
            "allowSoundReuse": allowSoundReuse,
            "soundSourceVideoId": soundSourceVideoId ?? NSNull(),
            "soundSourceUid": soundSourceUid ?? NSNull(),
            "soundSourceUsername": soundSourceUsername ?? NSNull(),
        ]
    }
}
