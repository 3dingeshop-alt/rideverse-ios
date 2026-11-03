import Foundation
import AVFoundation
import FirebaseFirestore
import FirebaseFunctions
import FirebaseStorage

enum FeedRepositoryError: LocalizedError {
    case videoTooLong(seconds: Int, limit: Int)
    case unreadableMedia

    var errorDescription: String? {
        switch self {
        case .videoTooLong(let seconds, let limit):
            return "Video ist zu lang: \(seconds)s (Limit \(limit)s)."
        case .unreadableMedia:
            return "Die ausgewählte Datei konnte nicht gelesen werden."
        }
    }
}

/// Shorts + Posts + Kommentare (Pendant zu FeedRepositoryImpl.kt und PostRepositoryImpl.kt).
final class FeedRepository {
    private var db: Firestore { Firestore.firestore() }
    private var storage: Storage { Storage.storage() }
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    func setModeratorHidden(item: FeedItem, hidden: Bool) async throws {
        let collection: String
        switch item {
        case .video: collection = "shorts"
        case .post: collection = "posts"
        }
        _ = try await functions.httpsCallable("setFeedContentModeration").call([
            "collection": collection,
            "contentId": item.id,
            "hidden": hidden,
        ])
    }

    // MARK: - Lesen

    func getFeed(limit: Int = 30) async throws -> [FeedItem] {
        async let shortsSnapshot = db.collection("shorts")
            .order(by: "createdAtEpochMillis", descending: true)
            .limit(to: limit)
            .getDocuments()
        async let postsSnapshot = db.collection("posts")
            .order(by: "createdAtEpochMillis", descending: true)
            .limit(to: limit)
            .getDocuments()

        var items: [FeedItem] = []
        if let shorts = try? await shortsSnapshot.documents {
            items += shorts.map { FeedItem.video(ShortVideo(id: $0.documentID, data: $0.data())) }
        }
        if let posts = try? await postsSnapshot.documents {
            items += posts.map { FeedItem.post(Post(id: $0.documentID, data: $0.data())) }
        }
        return items.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    func getShortsByAuthor(uid: String) async throws -> [ShortVideo] {
        let docs = try await db.collection("shorts").whereField("authorUid", isEqualTo: uid).getDocuments().documents
        return docs
            .map { ShortVideo(id: $0.documentID, data: $0.data()) }
            .sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    func getPostsByAuthor(uid: String) async throws -> [Post] {
        let docs = try await db.collection("posts").whereField("authorUid", isEqualTo: uid).getDocuments().documents
        return docs
            .map { Post(id: $0.documentID, data: $0.data()) }
            .sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    // MARK: - Liken / Aufrufe

    private func collectionName(for item: FeedItem) -> String {
        switch item {
        case .video: return "shorts"
        case .post: return "posts"
        }
    }

    /// Setzt oder entfernt den Like. Die Firestore-Regeln erlauben genau diese Änderung
    /// (likedUids +/- eigene UID, likeCount +/- 1).
    func setLike(item: FeedItem, userUid: String, liked: Bool) async throws {
        let ref = db.collection(collectionName(for: item)).document(item.id)
        if liked {
            try await ref.updateData([
                "likedUids": FieldValue.arrayUnion([userUid]),
                "likeCount": FieldValue.increment(Int64(1)),
            ])
        } else {
            try await ref.updateData([
                "likedUids": FieldValue.arrayRemove([userUid]),
                "likeCount": FieldValue.increment(Int64(-1)),
            ])
        }
    }

    func incrementViewCount(shortId: String) async {
        try? await db.collection("shorts").document(shortId).updateData(["viewCount": FieldValue.increment(Int64(1))])
    }

    // MARK: - Löschen

    func deleteItem(_ item: FeedItem) async throws {
        let collection = collectionName(for: item)
        try await db.collection(collection).document(item.id).delete()
        switch item {
        case .video:
            // Cloud Function cleanupDeletedShort entfernt Bunny-Medien und alte Storage-Dateien.
            break
        case .post:
            try? await storage.reference().child("posts/\(item.id)/image.jpg").delete()
        }
    }

    // MARK: - Erstellen

    func createPost(
        author: User,
        vehicleCategory: VehicleCategory,
        type: PostType,
        text: String,
        imageJpegData: Data?
    ) async throws -> Post {
        let postId = UUID().uuidString
        var post = Post(
            id: postId,
            authorUid: author.uid,
            authorUsername: author.username,
            authorAvatarUrl: author.avatarUrl,
            authorIsVerified: author.isVerified,
            vehicleCategory: vehicleCategory,
            type: type,
            text: text,
            createdAtEpochMillis: .nowMillis
        )
        // Firestore-Dokument ZUERST anlegen: die Storage-Regel prüft darüber die authorUid.
        try await db.collection("posts").document(postId).setData(post.asFirestoreData)

        do {
            if type == .image, let imageJpegData {
                let ref = storage.reference().child("posts/\(postId)/image.jpg")
                let metadata = StorageMetadata()
                metadata.contentType = "image/jpeg"
                _ = try await ref.putDataAsync(imageJpegData, metadata: metadata)
                post.imageUrl = try await ref.downloadURL().absoluteString
                try await db.collection("posts").document(postId).setData(post.asFirestoreData)
            }
        } catch {
            try? await db.collection("posts").document(postId).delete()
            throw error
        }
        return post
    }

    /// Lädt ein Video hoch. [fileURL] ist die (ggf. bereits komprimierte) lokale Datei.
    func uploadShort(
        author: User,
        vehicleCategory: VehicleCategory,
        caption: String,
        fileURL: URL,
        durationSeconds: Int,
        maxDurationSeconds: Int
    ) async throws -> ShortVideo {
        guard durationSeconds <= maxDurationSeconds else {
            throw FeedRepositoryError.videoTooLong(seconds: durationSeconds, limit: maxDurationSeconds)
        }
        let shortId = UUID().uuidString
        var short = ShortVideo(
            id: shortId,
            authorUid: author.uid,
            authorUsername: author.username,
            authorAvatarUrl: author.avatarUrl,
            authorIsVerified: author.isVerified,
            vehicleCategory: vehicleCategory,
            caption: caption,
            durationSeconds: durationSeconds,
            createdAtEpochMillis: .nowMillis,
            isPlusOnlyLength: durationSeconds > ShortVideo.freeMaxDurationSeconds
        )
        _ = try await functions.httpsCallable("reserveShortUpload").call(["shortId": shortId])

        do {
            let result = try await functions.httpsCallable("prepareBunnyShortUpload").call([
                "shortId": shortId,
                "caption": caption,
            ])
            guard let data = result.data as? [String: Any],
                  let libraryId = data["libraryId"] as? String,
                  let videoId = data["videoId"] as? String,
                  let expiration = (data["expirationTime"] as? NSNumber)?.int64Value,
                  let signature = data["signature"] as? String,
                  let videoUrl = data["videoUrl"] as? String,
                  let thumbnailUrl = data["thumbnailUrl"] as? String else {
                throw NSError(domain: "BunnyUpload", code: 5, userInfo: [NSLocalizedDescriptionKey: "Bunny hat ungültige Upload-Daten zurückgegeben."])
            }
            let credentials = BunnyUploadCredentials(
                libraryId: libraryId,
                videoId: videoId,
                expirationTime: expiration,
                signature: signature,
                videoUrl: videoUrl,
                thumbnailUrl: thumbnailUrl
            )
            try await BunnyTusUploader.upload(fileURL: fileURL, title: caption, credentials: credentials) { _ in }
            short.videoUrl = credentials.videoUrl
            short.thumbnailUrl = credentials.thumbnailUrl
            short.bunnyLibraryId = credentials.libraryId
            short.bunnyVideoId = credentials.videoId
            try await db.collection("shorts").document(shortId).setData(short.asFirestoreData)
            _ = try await functions.httpsCallable("finalizeShortUpload").call(["shortId": shortId, "succeeded": true])
        } catch {
            try? await db.collection("shorts").document(shortId).delete()
            _ = try? await functions.httpsCallable("finalizeShortUpload").call(["shortId": shortId, "succeeded": false])
            throw error
        }
        return short
    }

    // MARK: - Kommentare

    func getComments(item: FeedItem) async throws -> [Comment] {
        let docs = try await db.collection(collectionName(for: item)).document(item.id)
            .collection("comments")
            .order(by: "createdAtEpochMillis", descending: false)
            .limit(to: 100)
            .getDocuments()
            .documents
        return docs.map { Comment(id: $0.documentID, data: $0.data()) }
    }

    func addComment(item: FeedItem, author: User, text: String) async throws -> Comment {
        let parent = db.collection(collectionName(for: item)).document(item.id)
        let ref = parent.collection("comments").document()
        var comment = Comment(
            id: ref.documentID,
            parentId: item.id,
            authorUid: author.uid,
            authorUsername: author.username,
            authorAvatarUrl: author.avatarUrl,
            authorIsVerified: author.isVerified,
            text: text,
            createdAtEpochMillis: .nowMillis
        )
        comment.id = ref.documentID
        try await ref.setData(comment.asFirestoreData)
        try? await parent.updateData(["commentCount": FieldValue.increment(Int64(1))])
        return comment
    }

    func deleteComment(item: FeedItem, commentId: String) async throws {
        let parent = db.collection(collectionName(for: item)).document(item.id)
        try await parent.collection("comments").document(commentId).delete()
        try? await parent.updateData(["commentCount": FieldValue.increment(Int64(-1))])
    }
}

// MARK: - Video-Aufbereitung

enum VideoPreparation {
    /// Dauer in ganzen Sekunden (aufgerundet).
    static func durationSeconds(of url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { throw FeedRepositoryError.unreadableMedia }
        return Int(seconds.rounded(.up))
    }

    /// Wandelt das Video in ein kompaktes MP4 um (kleiner Upload, überall abspielbar). Schlägt die
    /// Umwandlung fehl, wird die Originaldatei zurückgegeben.
    static func compressToMP4(_ url: URL, highQuality: Bool) async -> URL {
        let asset = AVURLAsset(url: url)
        let preset = highQuality ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { return url }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("upload-\(UUID().uuidString).mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        if session.status == .completed {
            return output
        }
        return url
    }
}
