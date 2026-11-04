import Foundation

/// Vereinheitlicht ScooterShorts-Videos und Text-/Bild-Posts zu einem einzigen, gemischten Feed.
/// Spiegelt presentation/feed/FeedItem.kt (dort als sealed interface, hier als enum).
enum FeedItem: Identifiable, Equatable {
    case video(ShortVideo)
    case post(Post)

    var id: String {
        switch self {
        case .video(let short): return short.id
        case .post(let post): return post.id
        }
    }

    var authorUid: String {
        switch self {
        case .video(let short): return short.authorUid
        case .post(let post): return post.authorUid
        }
    }

    var authorUsername: String {
        switch self {
        case .video(let short): return short.authorUsername
        case .post(let post): return post.authorUsername
        }
    }

    var authorAvatarUrl: String? {
        switch self {
        case .video(let short): return short.authorAvatarUrl
        case .post(let post): return post.authorAvatarUrl
        }
    }

    var authorIsVerified: Bool {
        switch self {
        case .video(let short): return short.authorIsVerified
        case .post(let post): return post.authorIsVerified
        }
    }

    var likeCount: Int {
        switch self {
        case .video(let short): return short.likeCount
        case .post(let post): return post.likeCount
        }
    }

    var commentCount: Int {
        switch self {
        case .video(let short): return short.commentCount
        case .post(let post): return post.commentCount
        }
    }

    var likedUids: [String] {
        switch self {
        case .video(let short): return short.likedUids
        case .post(let post): return post.likedUids
        }
    }

    var createdAtEpochMillis: Int64 {
        switch self {
        case .video(let short): return short.createdAtEpochMillis
        case .post(let post): return post.createdAtEpochMillis
        }
    }

    var vehicleCategory: VehicleCategory {
        switch self {
        case .video(let short): return short.vehicleCategory
        case .post(let post): return post.vehicleCategory
        }
    }

    var isHiddenByModerator: Bool {
        switch self {
        case .video(let short): return short.isHiddenByModerator
        case .post(let post): return post.isHiddenByModerator
        }
    }

    func isLiked(by uid: String) -> Bool {
        likedUids.contains(uid)
    }
}

extension FeedItem { var isVideo: Bool { if case .video = self { return true }; return false } }
