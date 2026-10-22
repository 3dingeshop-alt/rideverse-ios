import Foundation

/// Neue Aktivität auf den eigenen Inhalten seit dem letzten Antippen der Benachrichtigungsleiste.
struct ActivitySummary: Equatable {
    var newLikes = 0
    var newComments = 0
    var newFollowers = 0

    var total: Int { newLikes + newComments + newFollowers }

    var label: String {
        if total == 0 { return "Keine neuen Benachrichtigungen" }
        var parts: [String] = []
        if newLikes > 0 { parts.append(newLikes == 1 ? "1 neuer Like" : "\(newLikes) neue Likes") }
        if newComments > 0 { parts.append(newComments == 1 ? "1 neuer Kommentar" : "\(newComments) neue Kommentare") }
        if newFollowers > 0 { parts.append(newFollowers == 1 ? "1 neuer Follower" : "\(newFollowers) neue Follower") }
        return parts.joined(separator: " · ")
    }
}

enum UploadState: Equatable {
    case idle
    case working(String)
    case success
    case failure(String)
}

/// Spiegelt FeedViewModel.kt: gemischter Feed (Shorts + Posts), Filter, Liken, Folgen, Blockieren,
/// Löschen, Kommentare, Upload und die lokale Benachrichtigungsleiste.
@MainActor
final class FeedViewModel: ObservableObject {
    @Published var items: [FeedItem] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var selectedCategory: VehicleCategory?
    @Published var blockedUids: Set<String> = []
    @Published var followingUids: Set<String> = []
    @Published var activity = ActivitySummary()
    @Published var toast: String?
    @Published var errorToast: String?
    @Published var uploadState: UploadState = .idle

    @Published var commentsItem: FeedItem?
    @Published var comments: [Comment] = []
    @Published var commentsLoading = false
    @Published private(set) var currentUserUid: String?
    @Published private(set) var currentUserRole: UserRole = .member

    private let feedRepo = FeedRepository()
    private let social = SocialRepository()
    private var viewedIds = Set<String>()
    private var didAutoSelectCategory = false
    private var lastTotals: (likes: Int, comments: Int, followers: Int) = (0, 0, 0)

    // MARK: - Sichtbare Inhalte

    private func isVisible(_ item: FeedItem) -> Bool {
        if item.isHiddenByModerator && item.authorUid != currentUserUid && currentUserRole == .member { return false }
        if blockedUids.contains(item.authorUid) { return false }
        if let selectedCategory { return item.vehicleCategory == selectedCategory }
        return true
    }

    var videos: [FeedItem] {
        items.filter { item in
            if case .video = item { return isVisible(item) }
            return false
        }
    }

    var posts: [FeedItem] {
        items.filter { item in
            if case .post = item { return isVisible(item) }
            return false
        }
    }

    // MARK: - Laden

    func load(user: User) async {
        currentUserUid = user.uid
        currentUserRole = user.role
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        if !didAutoSelectCategory, let first = user.vehicleCategories.first {
            selectedCategory = first
            didAutoSelectCategory = true
        }

        async let blocked = social.getBlockedUids()
        async let following = social.getFollowingUids()
        if let b = try? await blocked { blockedUids = b }
        if let f = try? await following { followingUids = f }

        do {
            items = try await feedRepo.getFeed()
        } catch {
            loadError = error.localizedDescription
        }
        refreshActivity(user: user)
    }

    func selectCategory(_ category: VehicleCategory?) {
        didAutoSelectCategory = true
        selectedCategory = category
    }

    // MARK: - Benachrichtigungsleiste (rein lokal, keine Cloud Function)

    private func defaultsKey(_ name: String, _ uid: String) -> String { "activity_\(name)_\(uid)" }

    func refreshActivity(user: User) {
        let mine = items.filter { $0.authorUid == user.uid }
        let likes = mine.reduce(0) { $0 + $1.likeCount }
        let comments = mine.reduce(0) { $0 + $1.commentCount }
        let followers = Int(user.followerCount)
        lastTotals = (likes, comments, followers)

        let defaults = UserDefaults.standard
        let keyL = defaultsKey("likes", user.uid)
        let keyC = defaultsKey("comments", user.uid)
        let keyF = defaultsKey("followers", user.uid)
        guard let seenL = defaults.object(forKey: keyL) as? Int,
              let seenC = defaults.object(forKey: keyC) as? Int,
              let seenF = defaults.object(forKey: keyF) as? Int else {
            // Erster Start: aktuellen Stand als "gesehen" merken, nichts als neu melden.
            defaults.set(likes, forKey: keyL)
            defaults.set(comments, forKey: keyC)
            defaults.set(followers, forKey: keyF)
            activity = ActivitySummary()
            return
        }
        // Gesunkene Summen (z.B. Beitrag gelöscht) senken die Basis mit.
        let baseL = min(seenL, likes)
        let baseC = min(seenC, comments)
        let baseF = min(seenF, followers)
        defaults.set(baseL, forKey: keyL)
        defaults.set(baseC, forKey: keyC)
        defaults.set(baseF, forKey: keyF)
        activity = ActivitySummary(newLikes: likes - baseL, newComments: comments - baseC, newFollowers: followers - baseF)
    }

    func markActivitySeen(user: User) {
        let defaults = UserDefaults.standard
        defaults.set(lastTotals.likes, forKey: defaultsKey("likes", user.uid))
        defaults.set(lastTotals.comments, forKey: defaultsKey("comments", user.uid))
        defaults.set(lastTotals.followers, forKey: defaultsKey("followers", user.uid))
        activity = ActivitySummary()
    }

    // MARK: - Liken

    private func applyLike(_ item: FeedItem, uid: String, like: Bool) -> FeedItem {
        switch item {
        case .video(var short):
            let has = short.likedUids.contains(uid)
            if like && !has {
                short.likedUids.append(uid)
                short.likeCount += 1
            } else if !like && has {
                short.likedUids.removeAll { $0 == uid }
                short.likeCount = max(0, short.likeCount - 1)
            }
            return .video(short)
        case .post(var post):
            let has = post.likedUids.contains(uid)
            if like && !has {
                post.likedUids.append(uid)
                post.likeCount += 1
            } else if !like && has {
                post.likedUids.removeAll { $0 == uid }
                post.likeCount = max(0, post.likeCount - 1)
            }
            return .post(post)
        }
    }

    private func replace(_ newItem: FeedItem) {
        if let index = items.firstIndex(where: { $0.id == newItem.id }) {
            items[index] = newItem
        }
    }

    func toggleLike(_ item: FeedItem, user: User) async {
        guard let current = items.first(where: { $0.id == item.id }) else { return }
        let wasLiked = current.isLiked(by: user.uid)
        replace(applyLike(current, uid: user.uid, like: !wasLiked))
        do {
            try await feedRepo.setLike(item: current, userUid: user.uid, liked: !wasLiked)
        } catch {
            if let latest = items.first(where: { $0.id == item.id }) {
                replace(applyLike(latest, uid: user.uid, like: wasLiked))
            }
            errorToast = "Like konnte nicht gespeichert werden."
        }
    }

    // MARK: - Folgen / Blockieren / Löschen

    func toggleFollow(authorUid: String, user: User) async {
        guard authorUid != user.uid else { return }
        let wasFollowing = followingUids.contains(authorUid)
        if wasFollowing { followingUids.remove(authorUid) } else { followingUids.insert(authorUid) }
        do {
            if wasFollowing {
                try await social.unfollow(targetUid: authorUid)
            } else {
                try await social.follow(targetUid: authorUid)
            }
        } catch {
            if wasFollowing { followingUids.insert(authorUid) } else { followingUids.remove(authorUid) }
            errorToast = "Folgen konnte nicht gespeichert werden."
        }
    }

    func blockUser(_ uid: String, user: User) async {
        guard uid != user.uid else { return }
        blockedUids.insert(uid)
        do {
            try await social.blockUser(blockedUid: uid)
            toast = "Nutzer blockiert. Seine Beiträge werden nicht mehr angezeigt."
        } catch {
            blockedUids.remove(uid)
            errorToast = "Blockieren fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func deleteItem(_ item: FeedItem, user: User) async {
        guard item.authorUid == user.uid || user.role == .admin else { return }
        items.removeAll { $0.id == item.id }
        do {
            try await feedRepo.deleteItem(item)
        } catch {
            errorToast = "Löschen fehlgeschlagen: \(error.localizedDescription)"
            items = (try? await feedRepo.getFeed()) ?? items
        }
    }

    func setModeratorHidden(_ item: FeedItem, hidden: Bool, user: User) async {
        guard user.role != .member else { return }
        do {
            try await feedRepo.setModeratorHidden(item: item, hidden: hidden)
            var updated = item
            switch item {
            case .video(var short):
                short.isHiddenByModerator = hidden
                updated = .video(short)
            case .post(var post):
                post.isHiddenByModerator = hidden
                updated = .post(post)
            }
            replace(updated)
            toast = hidden ? "Beitrag für andere Nutzer gesperrt." : "Beitrag wieder freigegeben."
        } catch {
            errorToast = "Moderation fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    // MARK: - Aufrufe

    func onVideoViewed(_ id: String) {
        guard viewedIds.insert(id).inserted else { return }
        Task { await feedRepo.incrementViewCount(shortId: id) }
    }

    // MARK: - Kommentare

    func openComments(_ item: FeedItem) async {
        commentsItem = item
        comments = []
        commentsLoading = true
        defer { commentsLoading = false }
        comments = (try? await feedRepo.getComments(item: item)) ?? []
    }

    func closeComments() {
        commentsItem = nil
        comments = []
    }

    func addComment(_ text: String, user: User) async {
        guard let item = commentsItem else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let saved = try await feedRepo.addComment(item: item, author: user, text: trimmed)
            comments.append(saved)
            bumpCommentCount(itemId: item.id, delta: 1)
        } catch {
            errorToast = "Kommentar konnte nicht gesendet werden."
        }
    }

    func deleteComment(_ comment: Comment, user: User) async {
        guard let item = commentsItem else { return }
        guard comment.authorUid == user.uid || user.role == .admin else { return }
        comments.removeAll { $0.id == comment.id }
        do {
            try await feedRepo.deleteComment(item: item, commentId: comment.id)
            bumpCommentCount(itemId: item.id, delta: -1)
        } catch {
            errorToast = "Kommentar konnte nicht gelöscht werden."
            comments = (try? await feedRepo.getComments(item: item)) ?? comments
        }
    }

    private func bumpCommentCount(itemId: String, delta: Int) {
        guard let current = items.first(where: { $0.id == itemId }) else { return }
        switch current {
        case .video(var short):
            short.commentCount = max(0, short.commentCount + delta)
            replace(.video(short))
        case .post(var post):
            post.commentCount = max(0, post.commentCount + delta)
            replace(.post(post))
        }
    }

    // MARK: - Erstellen

    func uploadVideo(fileURL: URL, category: VehicleCategory, caption: String, user: User) async {
        uploadState = .working("Video wird vorbereitet …")
        var preparedURL: URL?
        do {
            let duration = try await VideoPreparation.durationSeconds(of: fileURL)
            let limit = user.isPlus ? ShortVideo.plusMaxDurationSeconds : ShortVideo.freeMaxDurationSeconds
            if duration > limit {
                throw FeedRepositoryError.videoTooLong(seconds: duration, limit: limit)
            }
            let prepared = await VideoPreparation.compressToMP4(fileURL, highQuality: user.isPlus)
            preparedURL = prepared
            uploadState = .working("Video wird hochgeladen …")
            let short = try await feedRepo.uploadShort(
                author: user,
                vehicleCategory: category,
                caption: caption,
                fileURL: prepared,
                durationSeconds: duration,
                maxDurationSeconds: limit
            )
            items.insert(.video(short), at: 0)
            uploadState = .success
        } catch {
            uploadState = .failure(error.localizedDescription)
        }
        try? FileManager.default.removeItem(at: fileURL)
        if let preparedURL, preparedURL != fileURL {
            try? FileManager.default.removeItem(at: preparedURL)
        }
    }

    func createPost(category: VehicleCategory, type: PostType, text: String, imageJpegData: Data?, user: User) async {
        uploadState = .working("Beitrag wird veröffentlicht …")
        do {
            let post = try await feedRepo.createPost(
                author: user,
                vehicleCategory: category,
                type: type,
                text: text,
                imageJpegData: imageJpegData
            )
            items.insert(.post(post), at: 0)
            uploadState = .success
        } catch {
            uploadState = .failure(error.localizedDescription)
        }
    }

    func resetUploadState() {
        uploadState = .idle
    }
}
