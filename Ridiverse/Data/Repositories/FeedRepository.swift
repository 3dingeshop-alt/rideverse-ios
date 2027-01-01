import Foundation
import AVFoundation
import FirebaseFirestore
import FirebaseFunctions
import FirebaseStorage
import FirebaseAuth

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

    /// Sound-Wiederverwendung (#73) nachträglich für ein eigenes, bereits veröffentlichtes Video ändern.
    /// `allowSoundReuse` ist keine Sicherheitsentscheidung (keine Rechte, Zähler oder Kontingente) und steht
    /// deshalb in den Firestore-Regeln auf der normalen Autor-Bearbeitungsliste, anders als z. B. `likeCount`.
    func setAllowSoundReuse(shortId: String, allowed: Bool) async throws {
        try await db.collection("shorts").document(shortId).updateData(["allowSoundReuse": allowed])
    }

    /// Prüft direkt am Server, ob der Ton eines Videos übernommen werden darf. Kopien erben die Sperre des Originals.
    /// Verbindlich entscheidet der Server beim Veröffentlichen (`functions/sound-permission.js`).
    func canReuseSound(of shortId: String) async throws -> Bool {
        let uid = Auth.auth().currentUser?.uid
        var next: String? = shortId
        var visited = Set<String>()
        while let id = next, visited.count < 5, visited.insert(id).inserted {
            let snapshot = try await db.collection("shorts").document(id).getDocument(source: .server)
            // Ein gelöschtes Original sperrt nichts mehr; das angetippte Video selbst muss es noch geben.
            guard let data = snapshot.data() else { return id != shortId }
            let blocked = data["allowSoundReuse"] as? Bool == false || data["isHiddenByModerator"] as? Bool == true
            if blocked, data["authorUid"] as? String != uid { return false }
            next = data["soundSourceVideoId"] as? String
            if next?.isEmpty == true { next = nil }
        }
        return true
    }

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

    func reportContent(item: FeedItem, reason: String) async throws {
        let collection = collectionName(for: item)
        let type = collection == "shorts" ? "short" : "post"
        _ = try await functions.httpsCallable("submitContentReport").call([
            "targetType": type, "targetId": item.id,
            "parentCollection": collection, "parentId": item.id, "reason": reason,
        ])
    }

    func reportComment(item: FeedItem, commentId: String, reason: String) async throws {
        let collection = collectionName(for: item)
        _ = try await functions.httpsCallable("submitContentReport").call([
            "targetType": "comment", "targetId": commentId,
            "parentCollection": collection, "parentId": item.id, "reason": reason,
        ])
    }

    // MARK: - Lesen
    func getOwnVideoStatus(id: String) async throws -> ShortVideo? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        let publicDoc = try await db.collection("shorts").document(id).getDocument()
        if let data = publicDoc.data(), data["authorUid"] as? String == uid { return ShortVideo(id:id,data:data) }
        let pending = try await db.collection("shortUploadReservations").document("\(uid)_\(id)").getDocument()
        guard let row = pending.data(), let data = row["shortData"] as? [String:Any] else { return nil }
        var video = ShortVideo(id:id,data:data)
        video.processingStatus = row["moderationDisplayState"] as? String ?? row["status"] as? String ?? "processing"
        return video
    }
    func reportProfile(uid: String, reason: String = "Unangemessenes Profil") async throws {
        _ = try await functions.httpsCallable("submitContentReport").call([
            "targetType": "profile", "targetId": uid, "reason": reason,
        ])
    }

    /// [isGroup]: Gruppen-Nachrichten liegen unter groups/, 1:1-Nachrichten unter conversations/.
    func reportMessage(id: String, conversationId: String, isGroup: Bool = false, reason: String = "Unangemessene Nachricht") async throws {
        _ = try await functions.httpsCallable("submitContentReport").call([
            "targetType": "message", "targetId": id, "parentId": conversationId,
            "parentCollection": isGroup ? "groups" : "conversations",
            "reason": reason,
        ])
    }

    func reportedMessages(conversationId: String) async throws -> Set<String> {
        guard let uid = Auth.auth().currentUser?.uid else { return [] }
        let docs = try await db.collection("contentReports").whereField("reporterUid", isEqualTo: uid).getDocuments().documents
        return Set(docs.filter { $0.data()["targetType"] as? String == "message" && $0.data()["parentId"] as? String == conversationId }
            .compactMap { $0.data()["targetId"] as? String })
    }

    /// `before`: nur Videos, die älter sind (Nachladen beim Weiterwischen).
    func getVideos(limit:Int=30,before:Int64?=nil,source:FirestoreSource = .default) async throws -> [FeedItem] {
        var query=db.collection("shorts").order(by:"createdAtEpochMillis",descending:true)
        if let before {query=query.whereField("createdAtEpochMillis",isLessThan:before)}
        let docs=try await query.limit(to:limit).getDocuments(source:source).documents
        return docs.map{.video(ShortVideo(id:$0.documentID,data:$0.data()))}
    }
    /// Videos, die der Server für diese Stunde zum Mischen ausgewählt hat – auch ältere außerhalb der ersten Seite.
    func getMixedVideos() async throws -> [FeedItem] {
        let now=Int64(Date().timeIntervalSince1970*1_000)
        let docs=try await db.collection("shorts").whereField("mixUntilEpochMillis",isGreaterThan:now).limit(to:20).getDocuments().documents
        return docs.map{.video(ShortVideo(id:$0.documentID,data:$0.data()))}
    }
    private static var knownOfficialUids: Set<String>?
    private static let officialUidsKey = "officialAccountUids"
    /// UIDs des offiziellen Kontos (eindeutiger Nutzername) und aller Admin-Konten; einmal je App-Start vom Server gelesen.
    /// Ohne Verbindung gilt der letzte bekannte Stand; ist gar keiner bekannt, wird ein Fehler geworfen statt geraten.
    func officialAccountUids() async throws -> Set<String> {
        if let known = Self.knownOfficialUids { return known }
        let users = db.collection("users")
        do {
            let named = try await users.whereField("usernameLower", isEqualTo: WeeklyTop.officialUsername).limit(to: 1).getDocuments(source: .server)
            let admins = try await users.whereField("role", isEqualTo: UserRole.admin.rawValue).limit(to: 20).getDocuments(source: .server)
            let uids = Set((named.documents + admins.documents).map { $0.documentID })
            Self.knownOfficialUids = uids
            UserDefaults.standard.set(Array(uids), forKey: Self.officialUidsKey)
            return uids
        } catch {
            guard let stored = UserDefaults.standard.stringArray(forKey: Self.officialUidsKey) else { throw error }
            return Set(stored)
        }
    }
    /// Videos der letzten sieben Tage für „Top der Woche“ (Rangfolge: `WeeklyTop`).
    func getVideosOfWeek(source:FirestoreSource = .default) async throws -> [ShortVideo] {
        let since=Int64.nowMillis-7*86_400_000
        let docs=try await db.collection("shorts").whereField("createdAtEpochMillis",isGreaterThan:since)
            .order(by:"createdAtEpochMillis",descending:true).limit(to:150).getDocuments(source:source).documents
        return docs.map{ShortVideo(id:$0.documentID,data:$0.data())}
    }
    func getPosts(limit:Int=30,before:Int64?=nil,source:FirestoreSource = .default) async throws -> [FeedItem] {
        var query=db.collection("posts").order(by:"createdAtEpochMillis",descending:true)
        if let before {query=query.whereField("createdAtEpochMillis",isLessThan:before)}
        let docs=try await query.limit(to:limit).getDocuments(source:source).documents
        return docs.map{.post(Post(id:$0.documentID,data:$0.data()))}
    }
    func getFeed(limit:Int=30) async throws -> [FeedItem] {
        async let videos=getVideos(limit:limit)
        async let posts=getPosts(limit:limit)
        return try await (videos+posts).sorted{$0.createdAtEpochMillis>$1.createdAtEpochMillis}
    }
    func getFollowingVideos(uids:Set<String>,limit:Int=30) async throws -> [FeedItem] {
        try await following("shorts",uids:uids,limit:limit){.video(ShortVideo(id:$0,data:$1))}
    }
    func getFollowingPosts(uids:Set<String>,limit:Int=30) async throws -> [FeedItem] {
        try await following("posts",uids:uids,limit:limit){.post(Post(id:$0,data:$1))}
    }
    private func following(_ collection:String,uids:Set<String>,limit:Int,make:(String,[String:Any])->FeedItem) async throws -> [FeedItem] {
        let authors=Array(uids).sorted();var result:[FeedItem]=[]
        for start in stride(from:0,to:authors.count,by:30) {
            let chunk=Array(authors[start..<min(authors.count,start+30)])
            let docs=try await db.collection(collection).whereField("authorUid",in:chunk).order(by:"createdAtEpochMillis",descending:true).limit(to:limit).getDocuments().documents
            result += docs.map{make($0.documentID,$0.data())}
        }
        return Array(result.sorted{$0.createdAtEpochMillis>$1.createdAtEpochMillis}.prefix(limit))
    }

    func getShortsByAuthor(uid: String) async throws -> [ShortVideo] {
        let docs = try await db.collection("shorts").whereField("authorUid", isEqualTo: uid).getDocuments().documents
        var videos = docs.map { ShortVideo(id: $0.documentID, data: $0.data()) }
        // Eigene Uploads bleiben während Bunnys Encoding privat, werden hier aber
        // angezeigt, damit der Nutzer den Status im Profil sehen kann.
        if Auth.auth().currentUser?.uid == uid {
            let pending = try await db.collection("shortUploadReservations")
                .whereField("ownerUid", isEqualTo: uid)
                .getDocuments().documents
            videos += pending.compactMap { doc in
                guard let status = doc.data()["status"] as? String, ["processing", "failed"].contains(status) else { return nil }
                guard let data = doc.data()["shortData"] as? [String: Any] else { return nil }
                var video = ShortVideo(id: doc.data()["shortId"] as? String ?? doc.documentID, data: data)
                video.processingStatus = doc.data()["moderationDisplayState"] as? String ?? status
                return video
            }
        }
        // Veröffentlichtes Video hat Vorrang: ein hängengebliebener Reservierungs-Eintrag
        // ("processing") darf ein bereits freigegebenes Video nicht überschreiben.
        return videos
            .reduce(into: [String: ShortVideo]()) { if $0[$1.id] == nil || $0[$1.id]?.processingStatus != "ready" { $0[$1.id] = $1 } }
            .values
            .sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    func checkShortProcessingStatus(shortId: String) async throws -> (ready: Bool, failed: Bool) {
        let result = try await functions.httpsCallable("checkBunnyShortStatus").call(["shortId": shortId])
        let data = result.data as? [String: Any]
        return (data?["ready"] as? Bool == true, data?["failed"] as? Bool == true)
    }

    func getPostsByAuthor(uid: String) async throws -> [Post] {
        let docs = try await db.collection("posts").whereField("authorUid", isEqualTo: uid).getDocuments().documents
        return docs
            .map { Post(id: $0.documentID, data: $0.data()) }
            .sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    /// Autor heftet/löst sein eigenes Video als "Spotlight" an (max. spotlightLimit, nur Anzeige –
    /// kein Sicherheits-Invariant, die Obergrenze prüft der Aufrufer, der beide Listen kennt).
    func setShortSpotlight(shortId: String, spotlight: Bool) async throws {
        _ = try await functions.httpsCallable("setProfileSpotlight").call(["collection": "shorts", "id": shortId, "spotlight": spotlight])
    }

    func setPostSpotlight(postId: String, spotlight: Bool) async throws {
        _ = try await functions.httpsCallable("setProfileSpotlight").call(["collection": "posts", "id": postId, "spotlight": spotlight])
    }

    // MARK: - Liken / Aufrufe

    private func collectionName(for item: FeedItem) -> String {
        switch item {
        case .video: return "shorts"
        case .post: return "posts"
        }
    }

    /// Likes are written exclusively by the authenticated server function.
    func setLike(item: FeedItem, userUid: String, liked: Bool) async throws -> (uids: [String], count: Int) {
        try await setLike(collection: collectionName(for: item), contentId: item.id, userUid: userUid, liked: liked)
    }

    /// Wie oben, aber nur mit Sammlung und ID – für nachgereichte Likes, deren Inhalt gerade nicht geladen ist.
    func setLike(collection: String, contentId: String, userUid: String, liked: Bool) async throws -> (uids: [String], count: Int) {
        guard Auth.auth().currentUser?.uid == userUid else {
            throw NSError(domain: "FeedLike", code: 401, userInfo: [NSLocalizedDescriptionKey: "Bitte erneut anmelden."])
        }
        let result = try await functions.httpsCallable("setFeedLike").call([
            "collection": collection, "contentId": contentId, "liked": liked,
        ])
        guard let data = result.data as? [String: Any], let count = data["likeCount"] as? NSNumber,
              let uids = data["likedUids"] as? [String] else {
            throw NSError(domain: "FeedLike", code: 500, userInfo: [NSLocalizedDescriptionKey: "Ungültige Serverantwort."])
        }
        return (uids, count.intValue)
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
        imageJpegData: Data?,
        extraImages: [Data] = [],
        soundFile: URL? = nil,
        soundTitle: String = ""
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
        let hasImage = type == .image && imageJpegData != nil
        if hasImage { await PendingImagePosts.begin(postId, uid: author.uid) }
        do {
            // Firestore-Dokument ZUERST anlegen: die Storage-Regel prüft darüber die authorUid.
            try await db.collection("posts").document(postId).setData(post.asFirestoreData)
            if type == .image, let imageJpegData {
                let ref = storage.reference().child("posts/\(postId)/image.jpg")
                let metadata = StorageMetadata()
                metadata.contentType = "image/jpeg"
                _ = try await ref.putDataAsync(imageJpegData, metadata: metadata)
                let first = try await ref.downloadURL().absoluteString
                post.imageUrl = first
                var update: [String: Any] = ["imageUrl": first]
                if !extraImages.isEmpty {
                    var all = [first]
                    for (index, data) in extraImages.prefix(9).enumerated() {
                        let extra = storage.reference().child("posts/\(postId)/image_\(index + 1).jpg")
                        _ = try await extra.putDataAsync(data, metadata: metadata)
                        all.append(try await extra.downloadURL().absoluteString)
                    }
                    post.imageUrls = all
                    update["imageUrls"] = all
                }
                if let soundFile {
                    let sound = storage.reference().child("posts/\(postId)/sound.m4a")
                    let audio = StorageMetadata()
                    audio.contentType = "audio/mp4"
                    _ = try await sound.putFileAsync(from: soundFile, metadata: audio)
                    post.soundUrl = try await sound.downloadURL().absoluteString
                    post.soundTitle = String(soundTitle.prefix(80))
                    update["soundUrl"] = post.soundUrl ?? ""
                    update["soundTitle"] = post.soundTitle ?? ""
                }
                // Alles auf einmal, damit die serverseitige Prüfung genau einmal mit allen Bildern läuft.
                try await db.collection("posts").document(postId).updateData(update)
            }
        } catch {
            do {
                try await db.collection("posts").document(postId).delete()
                if hasImage { await PendingImagePosts.finish(postId, uid: author.uid) }
            } catch {
                if hasImage { await PendingImagePosts.keepForCleanup(postId) }
            }
            throw error
        }
        if hasImage { await PendingImagePosts.finish(postId, uid: author.uid) }
        return post
    }

    /// Reserviert den Upload. Googles Bestätigung der Werbung (SSV) kann einige Sekunden nach dem Schließen der Anzeige eintreffen:
    /// Meldet der Server „AD_REWARD_PENDING“, wird kurz erneut gefragt (höchstens ca. 15 s). Wie Android.
    /// Freivideo und Werbepflicht laut Server. `uploadRule` 2: ein Video am Tag frei, jedes weitere mit Werbung.
    func uploadAllowance() async throws -> [String: Any] {
        let result = try await functions.httpsCallable("getShortUploadAllowance").call(["uploadRule": 2])
        return result.data as? [String: Any] ?? [:]
    }

    private func reserveShortUpload(shortId: String, adRewardNonce: String?, sponsored: Bool) async throws {
        var payload: [String: Any] = ["shortId": shortId, "platform": "ios", "uploadRule": 2]
        if let adRewardNonce { payload["adTried"] = true; if !adRewardNonce.isEmpty { payload["adRewardNonce"] = adRewardNonce } }
        // Sponsor-Video: Kontingent und Freigabe prüft allein der Server (Vertrag V2-Umbau-Vertrag-Sponsoren.md §2.3).
        if sponsored { payload["sponsored"] = true }
        for attempt in 0..<10 {
            do {
                _ = try await functions.httpsCallable("reserveShortUpload").call(payload)
                return
            } catch {
                let details = (error as NSError).userInfo[FunctionsErrorDetailsKey] as? [String: Any]
                let pending = details?["reason"] as? String == "AD_REWARD_PENDING"
                if !pending || attempt == 9 { throw error }
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    /// Lädt ein Video hoch. [fileURL] ist die (ggf. bereits komprimierte) lokale Datei.
    func uploadShort(
        shortId: String = UUID().uuidString,
        author: User,
        vehicleCategory: VehicleCategory,
        caption: String,
        fileURL: URL,
        durationSeconds: Int,
        maxDurationSeconds: Int,
        adRewardNonce: String? = nil,
        sponsored: Bool = false,
        allowSoundReuse: Bool = true,
        soundSourceVideoId: String? = nil,
        soundSourceUid: String? = nil,
        soundSourceUsername: String? = nil,
        progress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> ShortVideo {
        let cleanCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCaption.isEmpty else {
            throw NSError(domain: "RideVerseUpload", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bitte gib einen Videotitel ein."])
        }
        guard cleanCaption.count <= 80 else {
            throw NSError(domain: "RideVerseUpload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Der Videotitel darf höchstens 80 Zeichen haben."])
        }
        let hashtags = Array(Set(cleanCaption.matches(of: /#[\p{L}\p{N}_]+/).map { String($0.output).lowercased() })).sorted()
        guard cleanCaption.matches(of: /#[\p{L}\p{N}_]+/).count <= 3 else {
            throw NSError(domain: "RideVerseUpload", code: 3, userInfo: [NSLocalizedDescriptionKey: "Verwende höchstens drei Hashtags."])
        }
        guard durationSeconds <= maxDurationSeconds else {
            throw FeedRepositoryError.videoTooLong(seconds: durationSeconds, limit: maxDurationSeconds)
        }
        var short = ShortVideo(
            id: shortId,
            authorUid: author.uid,
            authorUsername: author.username,
            authorAvatarUrl: author.avatarUrl,
            authorIsVerified: author.isVerified,
            vehicleCategory: vehicleCategory,
            caption: caption,
            hashtags: hashtags,
            durationSeconds: durationSeconds,
            createdAtEpochMillis: .nowMillis,
            isPlusOnlyLength: durationSeconds > ShortVideo.freeMaxDurationSeconds,
            allowSoundReuse: allowSoundReuse,
            soundSourceVideoId: soundSourceVideoId,
            soundSourceUid: soundSourceUid,
            soundSourceUsername: soundSourceUsername
        )
        try await reserveShortUpload(shortId: shortId, adRewardNonce: adRewardNonce, sponsored: sponsored)

        var reservationFinalized = false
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
            short.videoUrl = credentials.videoUrl
            short.thumbnailUrl = credentials.thumbnailUrl
            short.bunnyLibraryId = credentials.libraryId
            short.bunnyVideoId = credentials.videoId
            try await BunnyTusUploader.upload(fileURL: fileURL, title: caption, credentials: credentials,
                finalizePayload: ["shortId": shortId, "succeeded": true, "shortData": short.asFirestoreData], progress: progress)
            reservationFinalized = true
            // Upload ist abgeschlossen; Encoding läuft weiter und der Beitrag bleibt
            // bis zur Freigabe privat. Die UI zeigt ihn als "wird verarbeitet".
            short.processingStatus = "processing"
            return short
        } catch {
            if !reservationFinalized {
                _ = try? await functions.httpsCallable("finalizeShortUpload").call(["shortId": shortId, "succeeded": false])
            }
            throw error
        }
    }

    // MARK: - Kommentare

    func getComments(item: FeedItem, source: FirestoreSource = .default) async throws -> [Comment] {
        let docs = try await db.collection(collectionName(for: item)).document(item.id)
            .collection("comments")
            .order(by: "createdAtEpochMillis", descending: false)
            .limit(to: 100)
            .getDocuments(source: source)
            .documents
        return docs.filter { $0.data()["isHiddenByModerator"] as? Bool != true }.map { Comment(id: $0.documentID, data: $0.data()) }
    }

    /// ID vorab, damit der Kommentar sofort angezeigt und ein zweiter Sendeversuch nie doppelt gespeichert wird.
    func newCommentId(item: FeedItem) -> String {
        db.collection(collectionName(for: item)).document(item.id).collection("comments").document().documentID
    }

    /// Kommentar-Likes schreibt wie die Feed-Likes ausschließlich der Server.
    func setCommentLike(item: FeedItem, commentId: String, liked: Bool) async throws -> (uids: [String], count: Int) {
        let result = try await functions.httpsCallable("setCommentLike").call([
            "collection": collectionName(for: item), "contentId": item.id, "commentId": commentId, "liked": liked,
        ])
        guard let data = result.data as? [String: Any], let count = data["likeCount"] as? NSNumber,
              let uids = data["likedUids"] as? [String] else {
            throw NSError(domain: "CommentLike", code: 500, userInfo: [NSLocalizedDescriptionKey: "Ungültige Serverantwort."])
        }
        return (uids, count.intValue)
    }

    func addComment(item: FeedItem, author: User, text: String, replyTo: Comment? = nil, stickerId: String? = nil, clientRequestId: String? = nil, commentId: String? = nil) async throws -> Comment {
        if let stickerId,CommentSticker.fromId(stickerId)==nil {throw FeedRepositoryError.unreadableMedia}
        if let sticker = CommentSticker.fromId(stickerId) ?? CommentSticker.fromCommand(text) {
            var payload: [String: Any] = ["collection": collectionName(for: item), "parentId": item.id, "stickerId": sticker.id]
            if let clientRequestId { payload["clientRequestId"] = clientRequestId }
            if let replyTo { payload["replyToId"] = replyTo.parentCommentId ?? replyTo.id }
            let callable=functions.httpsCallable("sendCommentSticker");callable.timeoutInterval=40
            let result = try await callable.call(payload)
            guard let data = result.data as? [String: Any], let saved = data["comment"] as? [String: Any], let id = saved["id"] as? String else { throw FeedRepositoryError.unreadableMedia }
            return Comment(id: id, data: saved)
        }
        let parent = db.collection(collectionName(for: item)).document(item.id)
        let ref = commentId.map { parent.collection("comments").document($0) } ?? parent.collection("comments").document()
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
        if let replyTo {
            comment.parentCommentId = replyTo.parentCommentId ?? replyTo.id
            comment.replyToUsername = replyTo.authorUsername
        }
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
    /// Umwandlung fehl, wird die Originaldatei zurückgegeben. HDR wird dabei zu normalem Farbraum (`HDRToSDR`).
    static func compressToMP4(_ url: URL, highQuality: Bool) async -> URL {
        // Videos aus der Bearbeitung sind schon fertig verkleinert; ein zweiter Durchgang kostet nur Schärfe und Akku.
        if StudioReady.contains(url) { return url }
        let asset = AVURLAsset(url: url)
        // Upload quality is shared by free and Plus accounts; export still compresses to MP4.
        let preset = AVAssetExportPreset1920x1080
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { return url }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("upload-\(UUID().uuidString).mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        let compressed = session.status == .completed ? output : url
        guard let normal = await HDRToSDR.convert(compressed) else { return compressed }
        if compressed != url { try? FileManager.default.removeItem(at: compressed) }
        return normal
    }
}
