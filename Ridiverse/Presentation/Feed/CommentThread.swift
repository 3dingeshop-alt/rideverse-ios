import Foundation

enum CommentSort: CaseIterable, Identifiable {
    case top, newest
    var id: Self { self }
    var title: String { self == .top ? featureText("Beliebt", "Top") : featureText("Neu", "New") }
}

/// Kommentare eines Videos oder Beitrags. Jede Aktion wirkt sofort in der Liste und wird im Hintergrund gespeichert;
/// lehnt der Server ab, springt sie mit einer kurzen Meldung zurück. Lebt im `FeedViewModel` weiter, wenn das Blatt zugeht.
@MainActor
final class CommentThread: ObservableObject {
    let item: FeedItem
    @Published private(set) var comments: [Comment] = []
    @Published private(set) var isLoading = false
    @Published private(set) var loadFailed = false
    @Published private(set) var sort: CommentSort = .top
    /// Gewünschter Like-Zustand, bis der Server ihn bestätigt.
    @Published private var likeWishes: [String: Bool] = [:]
    @Published var toast: String?
    @Published var errorToast: String?

    private struct Outgoing {
        let author: User
        let text: String
        let replyTo: Comment?
        let stickerId: String?
        let requestId: String
    }

    private let repo = FeedRepository()
    private weak var feed: FeedViewModel?
    private var outgoing: [String: Outgoing] = [:]
    /// In dieser Sitzung selbst geschrieben: steht oben und überlebt ein gleichzeitiges Neuladen.
    private var ownRecent: [String] = []
    private var removed = Set<String>()
    private var likesInFlight = Set<String>()
    /// Rang beim Laden bzw. Umsortieren, damit ein Like die Liste nicht unter dem Finger verschiebt.
    private var rank: [String: Int] = [:]

    init(item: FeedItem, feed: FeedViewModel) {
        self.item = item
        self.feed = feed
    }

    // MARK: - Laden und Reihenfolge

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if comments.isEmpty, let stored = try? await repo.getComments(item: item, source: .cache), !stored.isEmpty { merge(stored) }
        do {
            merge(try await repo.getComments(item: item))
            loadFailed = false
        } catch {
            loadFailed = comments.isEmpty
        }
    }

    private func merge(_ rows: [Comment]) {
        let local = Dictionary(comments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = rows.filter { !removed.contains($0.id) }.map { row -> Comment in
            if let known = local[row.id], known.delivery != .sent { return known }
            return row
        }
        let ids = Set(result.map(\.id))
        result += comments.filter { !ids.contains($0.id) && ownRecent.contains($0.id) }
        comments = result
        updateRank()
    }

    func select(_ value: CommentSort) {
        sort = value
        updateRank()
    }

    private func updateRank() {
        let ordered = comments.sorted { first, second in
            if sort == .top, first.likeCount != second.likeCount { return first.likeCount > second.likeCount }
            return first.createdAtEpochMillis > second.createdAtEpochMillis
        }
        rank = Dictionary(ordered.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }

    /// Hauptkommentare: eigene neue zuerst, dann nach gewählter Sortierung. Verwaiste Antworten bleiben sichtbar.
    func roots(_ shown: [Comment]) -> [Comment] {
        let ids = Set(shown.map(\.id))
        let main = shown.filter { comment in
            guard let parent = comment.parentCommentId else { return true }
            return !ids.contains(parent)
        }
        let mine = main.filter { ownRecent.contains($0.id) }.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
        let others = main.filter { !ownRecent.contains($0.id) }.sorted { (rank[$0.id] ?? 0) < (rank[$1.id] ?? 0) }
        return mine + others
    }

    // MARK: - Schreiben

    func send(text: String, sticker: CommentSticker?, replyTo: Comment?, author: User) {
        let requestId = UUID().uuidString
        let content = sticker?.title ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        var comment = Comment(
            // Sticker bekommen ihre endgültige ID vom Server.
            id: sticker == nil ? repo.newCommentId(item: item) : "local-" + requestId,
            parentId: item.id,
            authorUid: author.uid,
            authorUsername: author.username,
            authorAvatarUrl: author.avatarUrl,
            authorIsVerified: author.isVerified,
            text: content,
            createdAtEpochMillis: .nowMillis
        )
        comment.stickerId = sticker?.id
        if let replyTo {
            comment.parentCommentId = replyTo.parentCommentId ?? replyTo.id
            comment.replyToUsername = replyTo.authorUsername
        }
        outgoing[comment.id] = Outgoing(author: author, text: content, replyTo: replyTo, stickerId: sticker?.id, requestId: requestId)
        ownRecent.append(comment.id)
        RVHaptic.light()
        begin(comment)
    }

    func retry(_ comment: Comment) {
        guard comment.delivery == .failed, outgoing[comment.id] != nil else { return }
        begin(comment)
    }

    func discard(_ comment: Comment) {
        guard comment.delivery == .failed else { return }
        outgoing[comment.id] = nil
        ownRecent.removeAll { $0 == comment.id }
        comments.removeAll { $0.id == comment.id }
    }

    private func begin(_ comment: Comment) {
        var row = comment
        row.delivery = .sending
        if let index = comments.firstIndex(where: { $0.id == row.id }) { comments[index] = row } else { comments.append(row) }
        feed?.bumpCommentCount(item, delta: 1)
        Task { await deliver(row.id) }
    }

    private func deliver(_ id: String) async {
        guard let job = outgoing[id] else { return }
        do {
            let saved = try await repo.addComment(item: item, author: job.author, text: job.text, replyTo: job.replyTo,
                                                  stickerId: job.stickerId, clientRequestId: job.stickerId == nil ? nil : job.requestId,
                                                  commentId: job.stickerId == nil ? id : nil)
            outgoing[id] = nil
            if let index = ownRecent.firstIndex(of: id) { ownRecent[index] = saved.id }
            // Ein Neuladen kann den gespeicherten Sticker schon unter seiner endgültigen ID gebracht haben.
            if saved.id != id { comments.removeAll { $0.id == saved.id } }
            if let index = comments.firstIndex(where: { $0.id == id }) { comments[index] = saved }
            feed?.recordCommentInterest(item)
        } catch {
            if let index = comments.firstIndex(where: { $0.id == id }) { comments[index].delivery = .failed }
            feed?.bumpCommentCount(item, delta: -1)
            fail(job.stickerId == nil ? featureText("Kommentar nicht gesendet. Tippe darauf, um es erneut zu versuchen.", "Comment not sent. Tap it to try again.")
                                      : error.stickerErrorMessage)
        }
    }

    func delete(_ comment: Comment, user: User) {
        guard comment.authorUid == user.uid || user.role == .admin, comment.delivery == .sent,
              let index = comments.firstIndex(where: { $0.id == comment.id }) else { return }
        let current = comments.remove(at: index)
        removed.insert(comment.id)
        feed?.bumpCommentCount(item, delta: -1)
        Task {
            do {
                try await repo.deleteComment(item: item, commentId: comment.id)
            } catch {
                removed.remove(comment.id)
                if !comments.contains(where: { $0.id == comment.id }) { comments.insert(current, at: min(index, comments.count)) }
                feed?.bumpCommentCount(item, delta: 1)
                fail(featureText("Kommentar konnte nicht gelöscht werden.", "Could not delete the comment."))
            }
        }
    }

    func report(_ comment: Comment) async {
        guard let reason = await ReportReasonPrompt.ask() else { return }
        let key = reportKey(comment)
        ReportVisibility.shared.mark(key)
        do {
            try await repo.reportComment(item: item, commentId: comment.id, reason: reason)
            ReportVisibility.shared.mark(key)
            toast = NSLocalizedString("reported_sent", comment: "Report submitted")
        } catch {
            ReportVisibility.shared.unmark(key)
            fail(featureText("Meldung fehlgeschlagen: ", "Report failed: ") + error.localizedDescription)
        }
    }

    func reportKey(_ comment: Comment) -> String {
        (item.isVideo ? "shorts/" : "posts/") + item.id + "/comments/" + comment.id
    }

    // MARK: - Likes (Zähler und Personen erzeugt nur der Server)

    func isLiked(_ comment: Comment, uid: String) -> Bool { likeWishes[comment.id] ?? comment.likedUids.contains(uid) }

    func likeCount(_ comment: Comment, uid: String) -> Int {
        let stored = comment.likedUids.contains(uid)
        guard let wanted = likeWishes[comment.id], wanted != stored else { return comment.likeCount }
        return max(0, comment.likeCount + (wanted ? 1 : -1))
    }

    /// Auch das ältere Herz-Feld zählt als „gefällt dem Ersteller“. Der unbestätigte Wunsch zählt nur, wenn man selbst der Ersteller ist.
    func isLikedByCreator(_ comment: Comment, uid: String) -> Bool {
        if comment.heartedByAuthor { return true }
        return uid == item.authorUid ? isLiked(comment, uid: uid) : comment.likedUids.contains(item.authorUid)
    }

    func toggleLike(_ comment: Comment, uid: String) {
        guard comment.delivery == .sent else { return }
        let wanted = !isLiked(comment, uid: uid)
        likeWishes[comment.id] = wanted
        if wanted { RVHaptic.light() }
        guard likesInFlight.insert(comment.id).inserted else { return }
        Task { await syncLike(comment.id) }
    }

    /// Tippt man währenddessen erneut, wird danach der neueste Wunsch gesendet.
    private func syncLike(_ id: String) async {
        defer { likesInFlight.remove(id) }
        while let wanted = likeWishes[id] {
            do {
                let confirmed = try await repo.setCommentLike(item: item, commentId: id, liked: wanted)
                if let index = comments.firstIndex(where: { $0.id == id }) {
                    comments[index].likedUids = confirmed.uids
                    comments[index].likeCount = confirmed.count
                }
                if likeWishes[id] == wanted { likeWishes[id] = nil }
            } catch {
                likeWishes[id] = nil
                fail(featureText("Like konnte nicht gespeichert werden.", "Could not save the like."))
            }
        }
    }

    /// Ist das Blatt schon zu, erscheint die Meldung im Feed.
    private func fail(_ message: String) {
        if let feed, feed.commentsItem?.id != item.id { feed.errorToast = message } else { errorToast = message }
    }
}
