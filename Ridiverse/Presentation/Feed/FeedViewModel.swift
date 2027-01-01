import Foundation
import FirebaseCore
import FirebaseRemoteConfig
import FirebaseFirestore
import FirebaseFunctions
import Combine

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
    /// Anschau-Limit ist seit V2 für alle entfernt (Werbung läuft zwischendurch im Feed). Code bleibt für ein mögliches Wiedereinschalten.
    private static let viewLimitEnabled = false
    private static let viewLimitCountKey = "shorts_view_limit_count"
    private static let viewLimitWindowStartKey = "shorts_view_limit_window_start"
    private var viewCountKey:String {Self.viewLimitCountKey+"_"+(currentUserUid ?? "guest")}
    private var viewStartKey:String {Self.viewLimitWindowStartKey+"_"+(currentUserUid ?? "guest")}
    private var viewBonusKey:String {"shorts_view_limit_bonus_"+(currentUserUid ?? "guest")}
    private static let rewardViews = 5
    private static let viewLimitWindowSeconds: TimeInterval = 30 * 60

    @Published var items: [FeedItem] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var videosLoadError:String?
    @Published var postsLoadError:String?
    @Published var followingLoadError:String?
    @Published var followingLoading=false
    @Published var followingOnly=false
    @Published var feedChromeQuiet = false
    @Published var selectedCategory: VehicleCategory?
    /// Auswahl unter „Meine Fahrzeuge“: Der Feed zeigt zuerst alles daraus, andere Fahrzeugarten erst danach.
    private var chosenCategories: Set<VehicleCategory> = []
    private func matchesOwnVehicles(_ item: FeedItem) -> Bool { chosenCategories.isEmpty || chosenCategories.contains(item.vehicleCategory) }
    @Published var blockedUids: Set<String> = []
    @Published var followingUids: Set<String> = []
    @Published var activity = ActivitySummary()
    @Published var toast: String?
    @Published var errorToast: String?
    @Published var uploadState: UploadState = .idle
    @Published var lastUploadWasVideo = false
    /// Anteil des laufenden Video-Uploads (0…1); `nil`, solange nichts hochgeladen wird oder der Fortschritt unbekannt ist.
    @Published var uploadProgress: Double?
    /// Das zuletzt gestartete Video war ein Sponsor-Video (es wird vor der Veröffentlichung geprüft).
    @Published var lastUploadWasSponsored = false
    @Published private(set) var viewLimitReached = false
    @Published private(set) var viewLimitSecondsRemaining = 0
    /// Nach je 10 Videos: freiwilliges Angebot, gegen eine kurze Werbung 5 weitere Videos freizuschalten (nur Free-Nutzer).
    @Published var rewardNudgeDue = false

    @Published var commentsItem: FeedItem?
    /// Kommentare je Inhalt; bleiben im Speicher, damit sie beim erneuten Öffnen sofort da sind und im Hintergrund weitersenden.
    private var threads: [String: CommentThread] = [:]
    /// Neues seit dem letzten Besuch (`WelcomeBackPill`).
    @Published var welcomeBack: WelcomeBack?
    /// Nur der Feed-Tab zählt als Besuch, nicht einzeln geöffnete Videos.
    var tracksVisits = false
    private(set) var lastLoadAt = Date()
    @Published private(set) var currentUserUid: String?
    @Published private(set) var currentUserRole: UserRole = .member

    private let feedRepo = FeedRepository()
    private let uploadAd = RewardedAdPresenter()
    private let feedAd = RewardedAdPresenter()
    private let social = SocialRepository()
    private var viewedIds = Set<String>()
    private var interestRecorded = Set<String>()
    /// Stabilisiert die Reihenfolge während einer Feed-Sitzung, damit aktualisierte Zahlen
    /// die gerade laufende Seite nicht verschieben.
    private var rankedIds: [FeedStreamKind: [String]] = [:]
    /// Zuletzt gezeigte Seite je Fassung; alles bis dahin behält seinen Platz.
    private var activeIds: [FeedStreamKind: String] = [:]
    private var lastTotals: (likes: Int, comments: Int, followers: Int) = (0, 0, 0)
    private var isPlusUser = false
    private var freeViewsPer30Minutes = 30
    private var viewLimitTimer: Task<Void, Never>?
    private var processingTasks: [String: Task<Void, Never>] = [:]
    private var likesInFlight = Set<String>()
    private let likeOutbox = LikeOutbox()
    /// Vom Nutzer gewünschter, vom Server noch nicht bestätigter Like-Zustand, damit das Herz sofort umspringt.
    /// Zähler und `likedUids` kommen weiterhin nur vom Server.
    @Published private(set) var likeOverlay: [String: Bool] = [:]
    private static let likeRetryDelays: [UInt64] = [3, 15, 60]
    private var likeListeners: [String: ListenerRegistration] = [:]
    private var likeListenerOrder: [String] = []
    private static let maxLikeListeners = 12

    deinit { likeListeners.values.forEach { $0.remove() } }

    /// Hält Likes der zuletzt gezeigten Inhalte aktuell, ohne umzusortieren. Bewusst nicht für den ganzen geladenen Feed:
    /// Jeder Zuhörer kostet Akku und Lesezugriffe.
    func watchLikes(_ item: FeedItem) {
        let path = "\(item.isVideo ? "shorts" : "posts")/\(item.id)"
        likeListenerOrder.removeAll { $0 == path }
        likeListenerOrder.append(path)
        if likeListenerOrder.count > Self.maxLikeListeners {
            let oldest = likeListenerOrder.removeFirst()
            likeListeners.removeValue(forKey: oldest)?.remove()
        }
        guard likeListeners[path] == nil else { return }
        likeListeners[path] = Firestore.firestore().document(path).addSnapshotListener { [weak self] snapshot, _ in
            guard let data = snapshot?.data() else { return }
            let uids = data["likedUids"] as? [String] ?? []
            let count = (data["likeCount"] as? NSNumber)?.intValue ?? 0
            Task { @MainActor [weak self] in
                guard let self, let index = self.items.firstIndex(where: {
                    "\($0.isVideo ? "shorts" : "posts")/\($0.id)" == path
                }) else { return }
                let current = self.items[index]
                guard current.likeCount != count || current.likedUids != uids else { return }
                switch current {
                case .video(var video):
                    video.likedUids = uids; video.likeCount = count; self.items[index] = .video(video)
                case .post(var post):
                    post.likedUids = uids; post.likeCount = count; self.items[index] = .post(post)
                }
            }
        }
    }

    // MARK: - Sichtbare Inhalte

    /// Darf überhaupt erscheinen (nicht gesperrt, blockiert oder ausgeblendet) – unabhängig von der Fahrzeugart.
    func isShowable(_ item: FeedItem) -> Bool {
        if item.isHiddenByModerator && item.authorUid != currentUserUid && currentUserRole == .member { return false }
        if blockedUids.contains(item.authorUid) { return false }
        return pinnedIds.contains(item.id) || !hiddenIds.contains(item.id)
    }

    /// Wie `isShowable`, aber nur die gewählte bzw. die eigenen Fahrzeugarten (Bestenliste, „Seit deinem letzten Besuch“).
    /// Der Feed selbst blendet andere Fahrzeugarten nicht aus, sondern stellt sie hinten an (`stream`).
    func isVisible(_ item: FeedItem) -> Bool {
        guard isShowable(item) else { return false }
        if let selectedCategory { return item.vehicleCategory == selectedCategory }
        return pinnedIds.contains(item.id) || item.authorUid == currentUserUid || matchesOwnVehicles(item)
    }

    // MARK: - „Nicht interessiert“

    @Published private var hiddenIds = Set<String>()
    /// Gezielt geöffnete Inhalte (Suche, Link, Profil) erscheinen auch außerhalb der eigenen Fahrzeugarten.
    var pinnedIds = Set<String>()
    private var hiddenKey: String { "hidden_\(currentUserUid ?? "guest")" }
    private let startWithGood = Double.random(in: 0..<1) < NewFirstOrder.goodStartChance

    func notInterested(_ item: FeedItem) {
        hiddenIds.insert(item.id)
        let stored = (UserDefaults.standard.stringArray(forKey: hiddenKey) ?? []) + [item.id]
        UserDefaults.standard.set(Array(stored.suffix(500)), forKey: hiddenKey)
        for key in ["interest_\(currentUserUid ?? "guest")_\(item.vehicleCategory.rawValue)", "interest_\(currentUserUid ?? "guest")_author_\(item.authorUid)"] {
            UserDefaults.standard.set(max(-100, UserDefaults.standard.double(forKey: key) - 3), forKey: key)
        }
    }

    // MARK: - Videofeed und Beiträge

    /// Reiter „Beiträge“ ist offen (statt „Für dich“/„Gefolgt“).
    @Published private(set) var showsPosts = false
    private static let showsImagesKey = "feedShowsImages"
    /// „Bilder im Videofeed zeigen“: gilt für dieses Gerät, ab Werk an.
    @Published private(set) var showsImages = UserDefaults.standard.object(forKey: FeedViewModel.showsImagesKey) as? Bool ?? true

    private var videoKind: FeedStreamKind { FeedStreamKind(following: followingOnly, category: selectedCategory) }
    private var postsKind: FeedStreamKind { FeedStreamKind(posts: true, category: selectedCategory) }
    var streamKind: FeedStreamKind { showsPosts ? postsKind : videoKind }

    func openVideos(following: Bool) {
        showsPosts = false
        followingOnly = following
    }

    /// Die Liste beginnt beim Öffnen oben, deshalb ist noch keine Stelle fest.
    func openPosts() {
        if !showsPosts { activeIds[postsKind] = nil }
        followingOnly = false
        showsPosts = true
        loadMoreIfNeeded(after: nil)
    }

    /// Wirkt ab der nächsten Seite; Gezeigtes und die laufende Seite bleiben stehen, damit der Pager nicht springt.
    func setShowsImages(_ on: Bool) {
        guard on != showsImages else { return }
        UserDefaults.standard.set(on, forKey: Self.showsImagesKey)
        showsImages = on
        if on { resetUpcomingOrder(); return }
        let postIds = Set(items.filter { !$0.isVideo }.map { $0.id })
        for (kind, ids) in rankedIds where !kind.posts {
            var keep = 0
            if let active = activeIds[kind], let index = ids.firstIndex(of: active) { keep = index + 1 }
            let upcoming: [String] = ids.dropFirst(keep).filter { !postIds.contains($0) }
            rankedIds[kind] = Array(ids.prefix(keep)) + upcoming
        }
    }

    private func belongs(_ item: FeedItem, to kind: FeedStreamKind) -> Bool {
        guard isShowable(item) else { return false }
        if kind.posts && item.isVideo { return false }
        if let category = kind.category, item.vehicleCategory != category { return false }
        return !kind.following || followingUids.contains(item.authorUid)
    }

    /// Bei einer gezielt gewählten Fahrzeugart ist alles Passende gewollt, sonst nur die eigenen Fahrzeugarten.
    private func isWanted(_ item: FeedItem, in kind: FeedStreamKind) -> Bool { kind.category != nil || matchesOwnVehicles(item) }

    /// Nur echte Bildbeiträge dürfen in den Videofeed, keine Texte.
    private func isFeedImage(_ item: FeedItem) -> Bool {
        guard case .post(let post) = item else { return false }
        return post.type == .image && !post.mediaUrls.isEmpty
    }

    /// Inhalt des offenen Reiters.
    var stream: [FeedItem] { ordered(streamKind) }

    /// Erst alles aus den eigenen Fahrzeugarten, danach der Rest (`FeedStreamOrder`);
    /// später geladene Inhalte ändern nie die laufende oder eine schon gezeigte Seite.
    private func ordered(_ kind: FeedStreamKind) -> [FeedItem] {
        let candidates = items.filter { belongs($0, to: kind) }
        let byId = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var known = Set(rankedIds[kind] ?? [])
        // Im Videofeed lösen nur neue Videos eine Einsortierung aus; Bilder werden dabei selten mit eingestreut.
        let fresh = candidates.filter { $0.isVideo != kind.posts && known.insert($0.id).inserted }
        if !fresh.isEmpty {
            let now = Int64.nowMillis
            var images: [FeedItem]?
            if !kind.posts {
                images = []
                if showsImages { images = candidates.filter { isFeedImage($0) && !known.contains($0.id) } }
            }
            rankedIds[kind] = FeedStreamOrder.merge(
                ranked: rankedIds[kind] ?? [], active: activeIds[kind], byId: byId, fresh: fresh, images: images,
                first: { $0.authorUid == self.currentUserUid && now - $0.createdAtEpochMillis < 10 * 60_000 },
                preferred: { self.matchesOwnVehicles($0) },
                order: { self.recommendedOrder($0) }
            )
        }
        return (rankedIds[kind] ?? []).compactMap { byId[$0] }
    }

    var videos: [FeedItem] { ordered(videoKind).filter { $0.isVideo } }
    var posts: [FeedItem] { ordered(postsKind) }

    /// Merkt sich den am weitesten gesehenen Beitrag, damit die Liste beim Nachladen darüber nicht umsortiert.
    func onPostShown(_ item: FeedItem) {
        let kind = postsKind
        guard let ids = rankedIds[kind], let index = ids.firstIndex(of: item.id) else { return }
        if let active = activeIds[kind], let seen = ids.firstIndex(of: active), seen >= index { return }
        activeIds[kind] = item.id
    }

    /// Behält nur die festen Seiten; alles danach wird beim nächsten Zugriff neu sortiert.
    private func resetUpcomingOrder() {
        let shown = Set(items.map { $0.id })
        for (kind, ids) in rankedIds {
            let frozen = FeedStreamOrder.frozenCount(ids, active: activeIds[kind], isShown: { shown.contains($0) })
            rankedIds[kind] = Array(ids.prefix(frozen))
        }
    }

    /// „Meine Fahrzeuge“ wurde geändert: gilt sofort ab der übernächsten Seite, ohne neu zu laden.
    func updateOwnVehicles(_ categories: [VehicleCategory]) {
        let wanted = Set(categories)
        guard currentUserUid != nil, !wanted.isEmpty, wanted != chosenCategories else { return }
        objectWillChange.send()
        chosenCategories = wanted
        resetUpcomingOrder()
        loadMoreIfNeeded(after: activeIds[streamKind])
    }

    /// Springt zu einem Inhalt. Er rückt direkt hinter die laufende Seite, damit danach nichts übersprungen wird.
    func focus(_ id: String) {
        if let item = items.first(where: { $0.id == id }) { showsPosts = !item.isVideo }
        _ = stream
        let kind = streamKind
        if var ids = rankedIds[kind], let from = ids.firstIndex(of: id) {
            var target = 0
            if let active = activeIds[kind], let index = ids.firstIndex(of: active) { target = index + 1 }
            if from > target {
                ids.remove(at: from)
                ids.insert(id, at: target)
                rankedIds[kind] = ids
            }
        }
        searchFocusId = id
    }

    /// Neue Inhalte zuerst, dazwischen gut angekommene ältere (`NewFirstOrder`). Gilt für Videos und Beiträge.
    private func recommendedOrder(_ candidates: [FeedItem]) -> [FeedItem] {
        guard candidates.count > 1 else { return candidates }
        let uid = currentUserUid
        let likedAuthors = Set(candidates.filter { item in
            guard let uid else { return false }
            return item.isLiked(by: uid)
        }.map(\.authorUid))
        let now = Int64(Date().timeIntervalSince1970 * 1_000)
        let seen = Set((UserDefaults.standard.string(forKey: "seen_\(uid ?? "guest")") ?? "").split(separator: ",").map(String.init))
        let remaining = candidates.map { item -> (FeedItem, Double) in
            let interactions: Double = Double(item.likeCount) + Double(item.commentCount) * 2.0 + 1.0
            let engagement: Double
            if case .video(let short) = item {
                // Geglättete Interaktionsrate: neue Videos mit wenigen Aufrufen werden nicht über- oder unterschätzt.
                let smoothedRate: Double = interactions / (Double(max(0, short.viewCount)) + 20.0)
                engagement = min(1.0, max(0.0, smoothedRate * 4.0))
            } else {
                // Für Beiträge gibt es keine Aufrufzahlen.
                engagement = min(1.0, max(0.0, interactions / (interactions + 11.0)))
            }
            let affinity = max(-1.0,min(1.0, UserDefaults.standard.double(forKey: "interest_\(uid ?? "guest")_\(item.vehicleCategory.rawValue)") / 20.0))
            let authorAffinity = max(-1.0,min(1.0, UserDefaults.standard.double(forKey: "interest_\(uid ?? "guest")_author_\(item.authorUid)") / 20.0))
            // Für die älteren Videos zählt vor allem, wie gut sie ankamen.
            var score: Double = engagement * 0.40
            score += min(1.0, log10(Double(max(0, item.likeCount)) + 1.0) / 2.0) * 0.30
            score += affinity * 0.12
            score += authorAffinity * 0.12
            if followingUids.contains(item.authorUid) { score += 0.12 }
            if likedAuthors.contains(item.authorUid) { score += 0.04 }
            if seen.contains(item.id) { score -= 0.30 }
            if case .video(let short) = item, short.mixUntilEpochMillis > now { score += 0.22 } // stündliche Mischung vom Server
            score += Double.random(in: 0..<0.04) // etwas Abwechslung je Sitzung
            return (item, score)
        }

        func isNew(_ item: FeedItem) -> Bool { now - item.createdAtEpochMillis < NewFirstOrder.freshMillis && !seen.contains(item.id) }
        let new = FeedDiversity.order(remaining.filter { isNew($0.0) }.map { ($0.0, Double($0.0.createdAtEpochMillis)) },
                                      author: { $0.0.authorUid }, score: { $0.1 }, discovery: { _ in false })
        let older = FeedDiversity.order(remaining.filter { !isNew($0.0) }, author: { $0.0.authorUid }, score: { $0.1 }, discovery: { _ in false })
        let good = NewFirstOrder.spreadAuthors(older.map(\.0).filter { $0.authorUid != uid }, author: { $0.authorUid })
        let own = older.map(\.0).filter { $0.authorUid == uid }
        return NewFirstOrder.interleave(new: new.map(\.0), good: good, startWithGood: startWithGood) + own
    }

    @Published var searchFocusId: String?
    func includeSearchItem(_ item: FeedItem) {
        guard !item.isHiddenByModerator, !blockedUids.contains(item.authorUid) else { return }
        selectedCategory = nil
        followingOnly = false
        pinnedIds.insert(item.id)
        if !items.contains(where: { $0.id == item.id }) { items.append(item) }
        focus(item.id)
    }

    // MARK: Empfehlungs-Signale (lokal pro Konto)
    private func nudge(_ suffix: String, _ delta: Double) {
        guard let uid = currentUserUid else { return }
        let key = "interest_\(uid)_\(suffix)"
        UserDefaults.standard.set(max(-100, min(100, UserDefaults.standard.double(forKey: key) + delta)), forKey: key)
    }
    private func markSeen(_ id: String) {
        guard let uid = currentUserUid else { return }
        let key = "seen_\(uid)"
        var list = (UserDefaults.standard.string(forKey: key) ?? "").split(separator: ",").map(String.init).filter { $0 != id }
        list.append(id)
        UserDefaults.standard.set(list.suffix(400).joined(separator: ","), forKey: key)
    }
    private var activeVideoId: String?
    private var activeSince = Date()
    private func applySignal(_ item: FeedItem, _ delta: InterestDelta) {
        if delta.category != 0 { nudge(item.vehicleCategory.rawValue, delta.category) }
        if delta.author != 0 { nudge("author_\(item.authorUid)", delta.author) }
    }
    private func recordDwell(next: String) {
        if let previous = activeVideoId, previous != next, let item = items.first(where: { $0.id == previous }) {
            var duration = 0
            if case .video(let short) = item { duration = short.durationSeconds }
            applySignal(item, FeedSignals.watch(dwell: Date().timeIntervalSince(activeSince), durationSeconds: duration))
        }
        activeVideoId = next
        activeIds[videoKind] = next
        activeSince = Date()
    }
    /// Likes, Teilen und Folgen als starke Interessen-Signale.
    func recordLikeInterest(_ item: FeedItem) { applySignal(item, FeedSignals.like) }
    func recordShare(_ item: FeedItem) { applySignal(item, FeedSignals.share) }
    func recordFollowInterest(_ authorUid: String, following: Bool) { nudge("author_\(authorUid)", following ? 10 : -10) }

    func setPreference(_ item:FeedItem,more:Bool) {
        guard let uid=currentUserUid else{return}
        let key="interest_\(uid)_\(item.vehicleCategory.rawValue)"
        UserDefaults.standard.set(max(-100,min(100,UserDefaults.standard.double(forKey:key)+(more ? 12 : -12))),forKey:key)
        nudge("author_\(item.authorUid)", more ? 8 : -15)
        toast=featureText("Gespeichert. Wir berücksichtigen das beim nächsten Laden.","Saved. This will affect your next feed refresh.")
        // Never reorder the current session because of this action.
    }
    func recordWatchInterest(_ id:String) {
        guard let uid=currentUserUid,let item=items.first(where:{$0.id==id}),interestRecorded.insert(id).inserted else {return}
        let key="interest_\(uid)_\(item.vehicleCategory.rawValue)"
        UserDefaults.standard.set(min(100,UserDefaults.standard.double(forKey:key)+1),forKey:key)
    }

    // MARK: - Laden

    func load(user: User) async {
        if let currentUserUid, currentUserUid != user.uid { threads = [:]; items = []; rankedIds = [:]; activeIds = [:]; activeVideoId = nil }
        currentUserUid = user.uid
        lastLoadAt = Date()
        chosenCategories = Set(user.vehicleCategories)
        hiddenIds = Set(UserDefaults.standard.stringArray(forKey: "hidden_\(user.uid)") ?? [])
        currentUserRole = user.role
        isPlusUser = user.isPlus
        flushPendingLikes(uid: user.uid)
        // Einwilligung (UMP) früh klären, damit Anzeigen bereitstehen; ohne eingetragene Anzeigen-IDs und für Plus passiert nichts.
        if !user.isPlus, AdConfig.uploadAdsEnabled || AdConfig.feedAdsEnabled { Task { _ = await AdService.shared.prepare(for: user) } }
        if isPlusUser {
            viewLimitReached = false
            viewLimitTimer?.cancel()
        } else {
            refreshViewLimitState()
            // Die Einstellungen kommen im Hintergrund; der Feed wartet nicht darauf.
            Task { await loadViewLimitConfiguration() }
        }
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        // Ohne Auswahl unter „Meine Fahrzeuge“ zählen die Fahrzeuge aus der Garage.
        if chosenCategories.isEmpty { chosenCategories = Set(await GarageRepository().cachedScooters(ownerUid: user.uid).map { $0.vehicleCategory }) }

        // Zuerst der Stand vom Gerät (ohne Netz, sofort sichtbar), danach ersetzt ihn der Serverstand.
        let warm = await showStoredFeed()

        async let blocked = social.getBlockedUids()
        async let following = social.getFollowingUids()
        async let reports: Void = ReportVisibility.shared.refresh()
        async let videoRows = feedRepo.getVideos()
        async let postRows = feedRepo.getPosts()
        async let mixedRows = feedRepo.getMixedVideos()
        if chosenCategories.isEmpty, let own = try? await GarageRepository().getScooters(ownerUid: user.uid) {
            chosenCategories = Set(own.map { $0.vehicleCategory })
        }
        if let b = try? await blocked { blockedUids = b.union(pendingBlocks) }
        if let f = try? await following { followingUids = withFollowWishes(f) }
        await reports
        var loaded:[FeedItem]=[]
        videosLoadError=nil;postsLoadError=nil
        videosEnded=false;postsEnded=false
        do {let page=try await videoRows;loaded += page;videoCursor=page.map{$0.createdAtEpochMillis}.min();if page.count<Self.pageSize{videosEnded=true}}catch {videosLoadError=featureText("Videos konnten nicht geladen werden. Verbindung prüfen und erneut versuchen.","Could not load videos. Check your connection and try again.")}
        do {let page=try await postRows;loaded += page;postCursor=page.map{$0.createdAtEpochMillis}.min();if page.count<Self.pageSize{postsEnded=true}}catch {postsLoadError=featureText("Beiträge konnten nicht geladen werden. Verbindung prüfen und erneut versuchen.","Could not load posts. Check your connection and try again.")}
        if let mixed=try? await mixedRows{let known=Set(loaded.map{$0.id});loaded += mixed.filter{!known.contains($0.id)}}
        // Ohne Verbindung bleibt der Stand vom Gerät stehen, statt ihn durch nichts zu ersetzen.
        if !items.isEmpty && videosLoadError != nil && postsLoadError != nil {
            errorToast=featureText("Keine Verbindung. Du siehst den letzten Stand.","No connection. Showing the last saved feed.")
            return
        }
        if videosLoadError != nil || postsLoadError != nil {
            // Nur ein Teil kam an: Vom anderen bleibt der bisherige Stand, ohne Doppelte.
            let known=Set(loaded.map{$0.id})
            loaded += items.filter{($0.isVideo ? videosLoadError : postsLoadError) != nil && !known.contains($0.id)}
        }
        // Läuft schon eine Seite vom Gerätestand, bleibt sie mit allem davor stehen; nur was danach kommt, wird neu sortiert.
        if warm,let activeVideoId {
            if !loaded.contains(where:{$0.id==activeVideoId}),let running=items.first(where:{$0.id==activeVideoId}) {loaded.append(running)}
            items=loaded.sorted{$0.createdAtEpochMillis>$1.createdAtEpochMillis}
            resetUpcomingOrder()
        } else {
            items=loaded.sorted{$0.createdAtEpochMillis>$1.createdAtEpochMillis}
            rankedIds=[:];activeIds=[:]
        }
        _ = stream
        updateWelcomeBack(uid:user.uid)
        if let ownVideos=try? await feedRepo.getShortsByAuthor(uid:user.uid){ownVideos.filter{$0.processingStatus=="processing"}.forEach{monitorProcessing(shortId:$0.id)}}
        if videosLoadError != nil && postsLoadError != nil {loadError=videosLoadError}
        refreshActivity(user: user)
        // Reichen die eigenen Fahrzeugarten der ersten Ladung nicht, gleich weitersuchen (nur im Haupt-Feed).
        if tracksVisits { Task { [weak self] in
            guard let self else { return }
            self.loadMoreIfNeeded(after: self.activeIds[self.streamKind])
        } }
    }

    /// Zeigt den zuletzt gespeicherten Feed. Nur beim ersten Laden, nie beim Aktualisieren.
    private func showStoredFeed() async -> Bool {
        guard items.isEmpty else { return false }
        if let stored = try? await social.getBlockedUids(source: .cache) { blockedUids = stored.union(pendingBlocks) }
        if let stored = try? await social.getFollowingUids(source: .cache) { followingUids = withFollowWishes(stored) }
        let storedVideos = (try? await feedRepo.getVideos(source: .cache)) ?? []
        let storedPosts = (try? await feedRepo.getPosts(source: .cache)) ?? []
        guard items.isEmpty, !(storedVideos.isEmpty && storedPosts.isEmpty) else { return false }
        items = (storedVideos + storedPosts).sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
        _ = stream
        return true
    }

    /// Zählt, was seit dem letzten Besuch dazukam (nur sichtbare, fremde Inhalte der ersten Ladung).
    private func updateWelcomeBack(uid: String) {
        guard tracksVisits else { return }
        let key = "feed_last_visit_\(uid)"
        let last = (UserDefaults.standard.object(forKey: key) as? NSNumber)?.int64Value ?? 0
        let now = Int64.nowMillis
        UserDefaults.standard.set(NSNumber(value: now), forKey: key)
        guard last > 0, now - last > WelcomeBack.minimumPauseMillis else { return }
        let fresh = items.filter { $0.createdAtEpochMillis > last && $0.authorUid != uid && isVisible($0) }
        let freshVideos = fresh.filter { $0.isVideo }
        guard !fresh.isEmpty else { return }
        welcomeBack = WelcomeBack(videos: freshVideos.count, posts: fresh.count - freshVideos.count, firstId: freshVideos.first?.id ?? fresh.first?.id)
    }

    // Nachladen: je Inhaltstyp ein eigener Zeitstempel-Cursor (ältester geladener Eintrag des Hauptfeeds), damit nichts übersprungen wird.
    private static let pageSize = 30
    private var videoCursor: Int64?
    private var postCursor: Int64?
    private var videosEnded = false
    private var postsEnded = false
    private var loadingMore = false
    /// Profil-Wiedergabe: nur die Videos der Person, kein Nachladen aus dem Hauptfeed.
    var allowsLoadMore = true
    /// Höchstens so viele Seiten je Anlauf, bis genug Passendes gefunden ist; der nächste Wisch sucht weiter.
    private static let pagesPerLoad = 3
    private static let enoughAhead = 6
    /// Jeder Reiter lädt nur seine eigene Art nach; für die wenigen Bilder im Videofeed reicht die erste Ladung.
    private func hasMorePages(_ kind: FeedStreamKind) -> Bool {
        kind.posts ? (!postsEnded && postCursor != nil) : (!videosEnded && videoCursor != nil)
    }

    /// Lädt nach, solange hinter der laufenden Seite kaum noch Inhalte aus den eigenen Fahrzeugarten warten – so kommen andere
    /// erst, wenn wirklich alles Eigene gezeigt ist.
    func loadMoreIfNeeded(after id: String?) {
        guard allowsLoadMore, hasMorePages(streamKind), !loadingMore else { return }
        let list = stream
        var start = 0
        if let id, let index = list.firstIndex(where: { $0.id == id }) { start = index + 1 }
        let kind = streamKind
        let ahead = list.dropFirst(start).filter { isWanted($0, in: kind) }.count
        if ahead < Self.enoughAhead { loadMore() }
    }

    func loadMore() {
        let kind = streamKind
        guard allowsLoadMore, !loadingMore, !isLoading, !items.isEmpty, hasMorePages(kind) else { return }
        loadingMore = true
        Task {
            defer { loadingMore = false }
            var found = 0
            for _ in 0..<Self.pagesPerLoad {
                guard hasMorePages(kind), let page = await nextPage(kind) else { return }
                // Inzwischen neu geladen oder nur noch Profil-Wiedergabe: Das Ergebnis passt nicht mehr dazu.
                guard allowsLoadMore, !isLoading else { return }
                let known = Set(items.map { $0.id })
                let additions = page.filter { !known.contains($0.id) }
                if !additions.isEmpty { items = (items + additions).sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis } }
                found += additions.filter { belongs($0, to: kind) && isWanted($0, in: kind) }.count
                if found >= Self.enoughAhead { return }
            }
        }
    }

    /// Nächste Seite des Reiters; `nil`, wenn nichts ankam (keine Verbindung).
    private func nextPage(_ kind: FeedStreamKind) async -> [FeedItem]? {
        var fresh: [FeedItem] = []
        var arrived = false
        if !kind.posts, !videosEnded, let cursor = videoCursor, let page = try? await feedRepo.getVideos(before: cursor) {
            arrived = true
            if page.count < Self.pageSize { videosEnded = true }
            if let oldest = page.map({ $0.createdAtEpochMillis }).min() { videoCursor = oldest }
            fresh += page
        }
        if kind.posts, !postsEnded, let cursor = postCursor, let page = try? await feedRepo.getPosts(before: cursor) {
            arrived = true
            if page.count < Self.pageSize { postsEnded = true }
            if let oldest = page.map({ $0.createdAtEpochMillis }).min() { postCursor = oldest }
            fresh += page
        }
        return arrived ? fresh : nil
    }

    func refreshSocial() async {
        if let blocked=try? await social.getBlockedUids(){blockedUids=blocked.union(pendingBlocks)}
        if let following=try? await social.getFollowingUids(){followingUids=withFollowWishes(following)}
    }
    func refreshFollowing() async {
        guard !followingLoading else{return};followingLoading=true;followingLoadError=nil
        defer {followingLoading=false}
        do {
            let following=try await social.getFollowingUids()
            var fresh=try await feedRepo.getFollowingVideos(uids:following)
            if let rows=try? await feedRepo.getFollowingPosts(uids:following) {fresh += rows}
            followingUids=withFollowWishes(following)
            let byID=Dictionary(fresh.map{($0.id,$0)},uniquingKeysWith:{first,_ in first})
            let existing=Set(items.map(\.id))
            items=items.map{byID[$0.id] ?? $0}+fresh.filter{!existing.contains($0.id)}
        }catch {followingLoadError=featureText("Deine gefolgten Inhalte konnten nicht geladen werden. Bitte erneut versuchen.","Could not load content from followed profiles. Please try again.")}
    }

    private func loadViewLimitConfiguration() async {
        guard FirebaseApp.app() != nil else { return }
        let remoteConfig = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #else
        settings.minimumFetchInterval = 3_600
        #endif
        remoteConfig.configSettings = settings
        remoteConfig.setDefaults(["free_views_per_30min": NSNumber(value: 30)])
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            remoteConfig.fetchAndActivate { [weak self] _, _ in
                let configuredLimit = remoteConfig["free_views_per_30min"].numberValue.intValue
                Task { @MainActor in
                    guard let self else {
                        continuation.resume()
                        return
                    }
                    self.freeViewsPer30Minutes = configuredLimit > 0 ? configuredLimit : 30
                    self.refreshViewLimitState()
                    continuation.resume()
                }
            }
        }
    }

    var viewAllowanceLabel:String {
        if !Self.viewLimitEnabled { return "" }
        if isPlusUser{return ""}
        let start=UserDefaults.standard.object(forKey:viewStartKey) as? Date
        let elapsed=start.map{Date().timeIntervalSince($0)} ?? Self.viewLimitWindowSeconds
        let count=elapsed>=0 && elapsed<Self.viewLimitWindowSeconds ? UserDefaults.standard.integer(forKey:viewCountKey):0
        // Nenner bleibt das Basis-Limit (z. B. 30); die Werbe-Prämie erhöht nur die noch freigegebenen Videos, nie die Obergrenze.
        let remaining=min(freeViewsPer30Minutes,max(0,effectiveViewLimit()-count))
        return "\(remaining) / \(freeViewsPer30Minutes) "+featureText("Videos","videos")
    }
    private func refreshViewLimitState() {
        guard Self.viewLimitEnabled, !isPlusUser else {
            viewLimitReached = false
            viewLimitSecondsRemaining = 0
            viewLimitTimer?.cancel()
            return
        }
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: viewCountKey)
        guard count > effectiveViewLimit(),
              let windowStart = defaults.object(forKey: viewStartKey) as? Date else {
            viewLimitReached = false
            viewLimitSecondsRemaining = 0
            viewLimitTimer?.cancel()
            return
        }
        let remaining = max(0, Self.viewLimitWindowSeconds - Date().timeIntervalSince(windowStart))
        guard remaining > 0 else {
            defaults.removeObject(forKey: viewCountKey)
            defaults.removeObject(forKey: viewStartKey)
            defaults.removeObject(forKey: viewBonusKey)
            viewLimitReached = false
            viewLimitSecondsRemaining = 0
            viewLimitTimer?.cancel()
            return
        }
        viewLimitReached = true
        viewLimitSecondsRemaining = Int(ceil(remaining))
        scheduleViewLimitRefresh()
    }

    /// Basis-Limit plus Werbe-Prämie – nur innerhalb des laufenden 30-Minuten-Fensters; danach wieder nur das Basis-Limit.
    private func effectiveViewLimit() -> Int {
        let defaults = UserDefaults.standard
        guard let start = defaults.object(forKey: viewStartKey) as? Date,
              Date().timeIntervalSince(start) >= 0, Date().timeIntervalSince(start) < Self.viewLimitWindowSeconds else { return freeViewsPer30Minutes }
        return freeViewsPer30Minutes + defaults.integer(forKey: viewBonusKey)
    }

    /// Werbung ansehen → 5 weitere Videos im laufenden Fenster. Die Obergrenze (Basis-Limit) und der nächste Countdown bleiben unberührt.
    func watchAdForMoreViews(user: User) async {
        guard !isPlusUser, AdConfig.feedAdsEnabled, await AdService.shared.prepare(for: user) else {
            errorToast = featureText("Die Werbung konnte gerade nicht geladen werden. Bitte versuche es gleich noch einmal.", "The ad could not be loaded right now. Please try again shortly.")
            return
        }
        switch await feedAd.present(unitID: AdConfig.rewardedFeedID, userID: user.uid, customData: nil) {
        case .rewarded:
            let defaults = UserDefaults.standard
            let now = Date()
            let start = defaults.object(forKey: viewStartKey) as? Date
            if start.map({ now.timeIntervalSince($0) >= Self.viewLimitWindowSeconds }) ?? true {
                defaults.set(now, forKey: viewStartKey); defaults.set(0, forKey: viewCountKey); defaults.set(0, forKey: viewBonusKey)
            }
            defaults.set(defaults.integer(forKey: viewBonusKey) + Self.rewardViews, forKey: viewBonusKey)
            refreshViewLimitState()
            toast = featureText("+5 Videos freigeschaltet", "+5 videos unlocked")
        case .cancelled: break
        case .unavailable:
            errorToast = featureText("Die Werbung konnte gerade nicht geladen werden. Bitte versuche es gleich noch einmal.", "The ad could not be loaded right now. Please try again shortly.")
        }
    }

    private func scheduleViewLimitRefresh() {
        guard viewLimitTimer == nil || viewLimitTimer?.isCancelled == true else { return }
        viewLimitTimer = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self, self.viewLimitReached {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self.refreshViewLimitState()
            }
            self?.viewLimitTimer = nil
        }
    }

    private func recordShortView() {
        guard Self.viewLimitEnabled, !isPlusUser else { return }
        let defaults = UserDefaults.standard
        let now = Date()
        let windowStart = defaults.object(forKey: viewStartKey) as? Date
        let windowExpired = windowStart.map { now.timeIntervalSince($0) >= Self.viewLimitWindowSeconds } ?? true
        let nextCount = windowExpired ? 1 : defaults.integer(forKey: viewCountKey) + 1
        if windowExpired { defaults.set(now, forKey: viewStartKey); defaults.removeObject(forKey: viewBonusKey) }
        defaults.set(nextCount, forKey: viewCountKey)
        // Alle 10 Videos ein freiwilliges Belohnungs-Angebot. Ob gerade eine Werbung bereitsteht, prüft watchAdForMoreViews.
        if nextCount > 0, nextCount % 10 == 0, AdConfig.feedAdsEnabled { rewardNudgeDue = true }
        refreshViewLimitState()
    }

    /// Eine Seite des Videofeeds ist zu sehen. Aufrufe zählt der Server nur für Videos.
    func onItemViewed(_ item: FeedItem) {
        guard !item.isVideo else { onVideoViewed(item.id); return }
        recordDwell(next: item.id)
        if viewedIds.insert(item.id).inserted { markSeen(item.id) }
    }

    func onVideoViewed(_ shortId: String) {
        recordDwell(next: shortId)
        guard viewedIds.insert(shortId).inserted else { return }
        markSeen(shortId)
        Task { await feedRepo.incrementViewCount(shortId: shortId) }
        recordShortView()
    }

    func selectCategory(_ category: VehicleCategory?) {
        selectedCategory = category
        loadMoreIfNeeded(after: activeIds[streamKind])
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

    private func replace(_ newItem: FeedItem) {
        if let index = items.firstIndex(where: { $0.id == newItem.id && $0.isVideo == newItem.isVideo }) {
            items[index] = newItem
        }
    }

    private func likeKey(_ item: FeedItem) -> String { LikeOutbox.key(item.isVideo ? "shorts" : "posts", item.id) }

    /// Anzeige des Herzens: zuerst der noch unbestätigte Wunsch, sonst der Serverstand.
    func isLiked(_ item: FeedItem, uid: String) -> Bool { likeOverlay[likeKey(item)] ?? item.isLiked(by: uid) }

    /// Angezeigte Like-Zahl: zählt den noch unbestätigten Wunsch sofort mit; der Server zieht nach.
    func displayLikeCount(_ item: FeedItem, uid: String) -> Int {
        guard let wanted = likeOverlay[likeKey(item)], wanted != item.isLiked(by: uid) else { return item.likeCount }
        return max(0, item.likeCount + (wanted ? 1 : -1))
    }

    func toggleLike(_ item: FeedItem, user: User) async {
        guard let current = items.first(where: { $0.id == item.id && $0.isVideo == item.isVideo }) else { return }
        let liked = !isLiked(current, uid: user.uid)
        if liked { recordLikeInterest(current); RVHaptic.light() }
        let intent = LikeIntent(collection: current.isVideo ? "shorts" : "posts", contentId: current.id, liked: liked)
        likeOverlay[intent.key] = liked
        likeOutbox.put(uid: user.uid, intent)
        await sendLike(uid: user.uid, first: intent)
    }

    /// Reicht Likes nach, die beim letzten Mal nicht mehr zum Server kamen (kein Netz, App geschlossen).
    private func flushPendingLikes(uid: String) {
        for intent in likeOutbox.pending(uid: uid) {
            if likeOverlay[intent.key] == nil { likeOverlay[intent.key] = intent.liked }
            Task { await sendLike(uid: uid, first: intent) }
        }
    }

    private func isDefinitiveLikeError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == "FeedLike" { return nsError.code == 401 }
        guard nsError.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: nsError.code) else { return false }
        return [.permissionDenied, .notFound, .invalidArgument, .unauthenticated, .failedPrecondition].contains(code)
    }

    /// Sendet den Wunsch an `setFeedLike` (idempotent). Tippt der Nutzer währenddessen erneut, wird danach der neueste
    /// Wunsch gesendet. Bei fehlendem Netz bleibt der Wunsch gespeichert; lehnt der Server endgültig ab, springt das Herz zurück.
    /// Verhalten identisch zu Android `FeedViewModel.sendLike`.
    private func sendLike(uid: String, first: LikeIntent) async {
        guard likesInFlight.insert(first.key).inserted else { return }
        defer { likesInFlight.remove(first.key) }
        var intent = first
        var attempt = 0
        while currentUserUid == uid {
            do {
                let confirmed = try await feedRepo.setLike(collection: intent.collection, contentId: intent.contentId, userUid: uid, liked: intent.liked)
                guard currentUserUid == uid else { return }
                if let index = items.firstIndex(where: { $0.id == intent.contentId && $0.isVideo == (intent.collection == "shorts") }) {
                    switch items[index] {
                    case .video(var video):
                        video.likedUids = confirmed.uids; video.likeCount = confirmed.count; items[index] = .video(video)
                    case .post(var post):
                        post.likedUids = confirmed.uids; post.likeCount = confirmed.count; items[index] = .post(post)
                    }
                }
                likeOutbox.remove(uid: uid, intent)
                guard let wanted = likeOverlay[intent.key], wanted != intent.liked else { likeOverlay[intent.key] = nil; return }
                intent = LikeIntent(collection: intent.collection, contentId: intent.contentId, liked: wanted); attempt = 0
            } catch {
                if isDefinitiveLikeError(error) {
                    likeOutbox.removeAll(uid: uid, key: intent.key)
                    likeOverlay[intent.key] = nil
                    errorToast = featureText("Like konnte nicht gespeichert werden.", "Could not save the like.")
                    return
                }
                guard attempt < Self.likeRetryDelays.count else { return }
                try? await Task.sleep(nanoseconds: Self.likeRetryDelays[attempt] * 1_000_000_000); attempt += 1
                if let wanted = likeOverlay[intent.key] { intent = LikeIntent(collection: intent.collection, contentId: intent.contentId, liked: wanted) }
            }
        }
    }

    // MARK: - Folgen / Blockieren / Löschen

    /// Gewünschter Folgen-Zustand, solange der Server ihn nicht bestätigt hat.
    private var followWishes: [String: Bool] = [:]
    private var followsInFlight = Set<String>()
    private var pendingBlocks = Set<String>()

    private func withFollowWishes(_ server: Set<String>) -> Set<String> {
        var result = server
        for (uid, wanted) in followWishes { if wanted { result.insert(uid) } else { result.remove(uid) } }
        return result
    }

    /// Schaltet sofort um. Je Person läuft höchstens eine Anfrage; schnelles Hin und Her sendet nur den letzten Wunsch nach.
    func toggleFollow(authorUid: String, user: User) async {
        guard authorUid != user.uid else { return }
        let wanted = !followingUids.contains(authorUid)
        recordFollowInterest(authorUid, following: wanted)
        followWishes[authorUid] = wanted
        followingUids = withFollowWishes(followingUids)
        if wanted { RVHaptic.light() }
        guard followsInFlight.insert(authorUid).inserted else { return }
        defer { followsInFlight.remove(authorUid) }
        var confirmed = !wanted
        while let target = followWishes[authorUid], target != confirmed {
            do {
                if target { try await social.follow(targetUid: authorUid) } else { try await social.unfollow(targetUid: authorUid) }
                confirmed = target
            } catch {
                followWishes[authorUid] = nil
                if confirmed { followingUids.insert(authorUid) } else { followingUids.remove(authorUid) }
                errorToast = featureText("Folgen konnte nicht gespeichert werden.", "Could not save the follow.")
                return
            }
        }
        followWishes[authorUid] = nil
    }

    func blockUser(_ uid: String, user: User) async {
        guard uid != user.uid else { return }
        pendingBlocks.insert(uid)
        blockedUids.insert(uid)
        defer { pendingBlocks.remove(uid) }
        do {
            try await social.blockUser(blockedUid: uid)
            toast = featureText("Nutzer blockiert. Seine Beiträge werden nicht mehr angezeigt.", "User blocked. Their posts are no longer shown.")
        } catch {
            blockedUids.remove(uid)
            errorToast = featureText("Blockieren fehlgeschlagen: ", "Blocking failed: ") + error.localizedDescription
        }
    }

    func deleteItem(_ item: FeedItem, user: User) async {
        guard item.authorUid == user.uid || user.role == .admin else { return }
        let index = items.firstIndex { $0.id == item.id && $0.isVideo == item.isVideo }
        if let index { items.remove(at: index) }
        do {
            try await feedRepo.deleteItem(item)
        } catch {
            // Der Rang bleibt gemerkt, das Video erscheint also wieder an seiner alten Stelle.
            if let index, !items.contains(where: { $0.id == item.id && $0.isVideo == item.isVideo }) { items.insert(item, at: min(index, items.count)) }
            errorToast = featureText("Löschen fehlgeschlagen: ", "Deleting failed: ") + error.localizedDescription
        }
    }

    /// Sound-Wiederverwendung (#73) für ein eigenes Video nachträglich an-/ausschalten.
    func setAllowSoundReuse(_ short: ShortVideo, allowed: Bool) async {
        updateVideo(short.id) { $0.allowSoundReuse = allowed }
        do {
            try await feedRepo.setAllowSoundReuse(shortId: short.id, allowed: allowed)
            toast = allowed ? featureText("Andere dürfen den Ton wieder verwenden.", "Others may use the sound again.")
                             : featureText("Der Ton kann nicht mehr neu verwendet werden.", "The sound can no longer be newly reused.")
        } catch {
            updateVideo(short.id) { $0.allowSoundReuse = !allowed }
            errorToast = featureText("Das hat nicht geklappt.", "That didn't work.")
        }
    }

    /// Ändert nur ein Feld am aktuellen Stand, damit zwischenzeitlich eingetroffene Zahlen erhalten bleiben.
    private func updateVideo(_ id: String, _ change: (inout ShortVideo) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id && $0.isVideo }), case .video(var short) = items[index] else { return }
        change(&short)
        items[index] = .video(short)
    }

    private func setHiddenLocally(_ item: FeedItem, _ hidden: Bool) {
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.isVideo == item.isVideo }) else { return }
        switch items[index] {
        case .video(var short): short.isHiddenByModerator = hidden; items[index] = .video(short)
        case .post(var post): post.isHiddenByModerator = hidden; items[index] = .post(post)
        }
    }

    func setModeratorHidden(_ item: FeedItem, hidden: Bool, user: User) async {
        guard user.role != .member else { return }
        setHiddenLocally(item, hidden)
        do {
            try await feedRepo.setModeratorHidden(item: item, hidden: hidden)
            toast = hidden ? "Beitrag für andere Nutzer gesperrt." : "Beitrag wieder freigegeben."
        } catch {
            setHiddenLocally(item, !hidden)
            errorToast = "Moderation fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func reportContent(_ item: FeedItem) async {
        guard let reason = await ReportReasonPrompt.ask() else { return }
        // Sofort einklappen; „gesendet“ steht erst da, wenn der Server die Meldung angenommen hat.
        let key = (item.isVideo ? "shorts/" : "posts/") + item.id
        ReportVisibility.shared.mark(key)
        do {
            try await feedRepo.reportContent(item: item, reason: reason)
            ReportVisibility.shared.mark(key)
            toast = NSLocalizedString("reported_sent", comment: "Report submitted")
        } catch {
            ReportVisibility.shared.unmark(key)
            errorToast = featureText("Meldung fehlgeschlagen: ", "Report failed: ") + error.localizedDescription
        }
    }

    // MARK: - Kommentare

    func openComments(_ item: FeedItem) {
        commentsItem = item
    }

    func closeComments() {
        commentsItem = nil
    }

    func thread(for item: FeedItem) -> CommentThread {
        let key = likeKey(item)
        if let known = threads[key] { return known }
        let thread = CommentThread(item: item, feed: self)
        threads[key] = thread
        return thread
    }

    func recordCommentInterest(_ item: FeedItem) { applySignal(item, FeedSignals.comment) }

    /// Kommentarzahl am Inhalt sofort mitführen; den gespeicherten Zähler ändert das Repository.
    func bumpCommentCount(_ item: FeedItem, delta: Int) {
        guard let index = items.firstIndex(where: { $0.id == item.id && $0.isVideo == item.isVideo }) else { return }
        switch items[index] {
        case .video(var short):
            short.commentCount = max(0, short.commentCount + delta); items[index] = .video(short)
        case .post(var post):
            post.commentCount = max(0, post.commentCount + delta); items[index] = .post(post)
        }
    }

    // MARK: - Erstellen

    func maxVideoSeconds(for user:User,sponsored:Bool=false)->Int {
        // Sponsor-Videos dürfen wie Plus-Videos bis zur Plus-Länge gehen (Vertrag §2.3); entschieden wird beim Server.
        let usesPlusLength=user.longVideoEligible || user.isPlus || sponsored
        let configured=RemoteConfig.remoteConfig()[usesPlusLength ? "plus_max_duration_sec":"free_max_duration_sec"].numberValue.intValue
        return configured>0 ? configured:(usesPlusLength ? ShortVideo.plusMaxDurationSeconds:ShortVideo.freeMaxDurationSeconds)
    }
    /// Maximale Videolänge mit Plus (nur für den dezenten Hinweis „Plus: bis … s“; die Durchsetzung liegt beim Server).
    var plusMaxVideoSeconds: Int {
        let configured=RemoteConfig.remoteConfig()["plus_max_duration_sec"].numberValue.intValue
        return configured>0 ? configured:ShortVideo.plusMaxDurationSeconds
    }
    func uploadVideo(fileURL: URL, category: VehicleCategory, caption: String, user: User, sponsored: Bool = false,
        allowSoundReuse: Bool = true, soundSourceVideoId: String? = nil, soundSourceUid: String? = nil, soundSourceUsername: String? = nil, draftStamp: String) async {
        lastUploadWasVideo = true
        lastUploadWasSponsored = sponsored
        uploadProgress = nil
        let shortId = UUID().uuidString
        // Ein Video am Tag ist ohne Werbung, jedes weitere braucht ein Werbevideo mit Prämie. Ob eins nötig ist, sagt und prüft der Server.
        // Sponsor-Videos belasten weder das Freivideo noch lösen sie Werbung aus (Vertrag §2.3).
        var adRewardNonce: String?
        // Admin-Konten: der Server verlangt nichts, ab dem zweiten Video am Tag kommt zur Kontrolle die Testanzeige.
        let videoKey = "rideverse.video.freeDay.\(user.uid)"
        let adminRepeat = user.role == .admin && UserDefaults.standard.string(forKey: videoKey) == Self.adDay
        if !user.isPlus, !sponsored {
            let allowance = (try? await feedRepo.uploadAllowance()) ?? [:]
            if adminRepeat || (allowance["adRequired"] as? Bool ?? true) {
                uploadState = .working(featureText("Werbung wird geladen …", "Loading ad …"))
                let nonce = UUID().uuidString
                switch await EffectAdGate.watch(user: user, customData: nonce) {
                case .watched: adRewardNonce = nonce
                // Werbung blockiert nie: Es zählt der Versuch (leerer Wert = versucht, keine Prämie).
                case .cancelled, .unavailable: adRewardNonce = ""
                }
            }
        }
        UserDefaults.standard.set(Self.adDay, forKey: videoKey)
        var draft = ShortVideo(id: shortId, authorUid: user.uid, caption: caption,
            createdAtEpochMillis: .nowMillis, processingStatus: "preparing")
        VideoUploadStatus.shared.update(draft)
        uploadState = .working(featureText("Video wird vorbereitet …", "Preparing video …"))
        var preparedURL: URL?
        do {
            let duration = try await VideoPreparation.durationSeconds(of: fileURL)
            let limit = maxVideoSeconds(for:user,sponsored:sponsored)
            if duration > limit {
                throw FeedRepositoryError.videoTooLong(seconds: duration, limit: limit)
            }
            let prepared = await VideoPreparation.compressToMP4(fileURL, highQuality: true)
            preparedURL = prepared
            uploadState = .working(featureText("Video wird hochgeladen …", "Uploading video …"))
            draft.processingStatus = "uploading"
            VideoUploadStatus.shared.update(draft)
            let short = try await feedRepo.uploadShort(
                shortId: shortId,
                author: user,
                vehicleCategory: category,
                caption: caption,
                fileURL: prepared,
                durationSeconds: duration,
                maxDurationSeconds: limit,
                adRewardNonce: adRewardNonce,
                sponsored: sponsored,
                allowSoundReuse: allowSoundReuse,
                soundSourceVideoId: soundSourceVideoId,
                soundSourceUid: soundSourceUid,
                soundSourceUsername: soundSourceUsername,
                progress: { [weak self] progress in
                    guard let self else { return }
                    // Nur bei spürbarer Änderung veröffentlichen, damit der Feed während des Uploads nicht bei jedem Schritt neu zeichnet.
                    let value = min(1, max(0, progress))
                    if value >= 1 || abs((self.uploadProgress ?? -1) - value) >= 0.01 { self.uploadProgress = value }
                    let next = UploadState.working(progress >= 1
                        ? NSLocalizedString("feed_status_video_processing", comment: "Video transcoding")
                        : NSLocalizedString("feed_status_video_uploading", comment: "Video upload"))
                    if self.uploadState != next { self.uploadState = next }
                }
            )
            VideoUploadStatus.shared.update(short)
            monitorProcessing(shortId: short.id, sponsored: sponsored)
            ComposerDraft.clear(user.uid, ifStamp: draftStamp)
            uploadProgress = nil
            if sponsored { await SponsorRepository.shared.invalidateStatus() }
            uploadState = .success
        } catch {
            draft.processingStatus = "failed"
            VideoUploadStatus.shared.update(draft)
            uploadProgress = nil
            if sponsored { await SponsorRepository.shared.invalidateStatus() }
            uploadState = .failure(SponsorErrorText.upload(error) ?? error.localizedDescription)
        }
        try? FileManager.default.removeItem(at: fileURL)
        if let preparedURL, preparedURL != fileURL {
            try? FileManager.default.removeItem(at: preparedURL)
        }
    }

    private func monitorProcessing(shortId: String, sponsored: Bool = false) {
        guard processingTasks[shortId] == nil else { return }
        // Sponsor-Videos warten auf die Admin-Freigabe: höchstens alle 30 s fragen (Vertrag §2.3), insgesamt ca. 10 Minuten.
        let rounds = sponsored ? 20 : 48
        let pause: UInt64 = sponsored ? 30_000_000_000 : 15_000_000_000
        processingTasks[shortId] = Task { [weak self] in
            defer { self?.processingTasks[shortId] = nil }
            for _ in 0..<rounds {
                guard !Task.isCancelled else { return }
                do {
                    let status = try await self?.feedRepo.checkShortProcessingStatus(shortId: shortId)
                    if status?.ready == true {
                        if let videos = try? await self?.feedRepo.getShortsByAuthor(uid: self?.currentUserUid ?? ""),
                           let readyVideo = videos.first(where: { $0.id == shortId }) {
                            if let self {
                                if self.items.contains(where: { $0.id == shortId }) { self.replace(.video(readyVideo)) }
                                else { self.items.append(.video(readyVideo)) }
                            }
                            VideoUploadStatus.shared.videos.removeAll { $0.id == shortId }
                        }
                        return
                    }
                    if status?.failed == true { return }
                } catch {
                    // Vorübergehender Netz- oder Bunny-Fehler: beim nächsten Intervall erneut versuchen.
                }
                try? await Task.sleep(nanoseconds: pause)
            }
        }
    }

    private static var adDay: String {
        ISO8601DateFormatter.string(from: Date(), timeZone: TimeZone(identifier: "Europe/Berlin") ?? .current, formatOptions: [.withFullDate])
    }

    func createPost(category: VehicleCategory, type: PostType, text: String, imageJpegData: Data?, user: User,
                    extraImages: [Data] = [], soundFile: URL? = nil, soundTitle: String = "", draftStamp: String) async {
        lastUploadWasVideo = false
        // Bilder wie Videos: ein Bild-Beitrag am Tag ohne Werbung, jeder weitere mit Werbevideo. Werbung blockiert nie.
        let day = Self.adDay
        let freeKey = "rideverse.post.freeDay.\(user.uid)"
        if imageJpegData != nil, UserDefaults.standard.string(forKey: freeKey) == day {
            uploadState = .working(featureText("Werbung wird geladen …", "Loading ad …"))
            _ = await EffectAdGate.watch(user: user)
        }
        uploadState = .working(featureText("Beitrag wird veröffentlicht …", "Publishing post …"))
        do {
            let post = try await feedRepo.createPost(
                author: user,
                vehicleCategory: category,
                type: type,
                text: text,
                imageJpegData: imageJpegData,
                extraImages: extraImages,
                soundFile: soundFile,
                soundTitle: soundTitle
            )
            // Der eigene neue Beitrag steht oben, auch wenn die Liste schon weiter gescrollt ist.
            if let ids = rankedIds[postsKind] { rankedIds[postsKind] = [post.id] + ids }
            items.insert(.post(post), at: 0)
            ComposerDraft.clear(user.uid, ifStamp: draftStamp)
            if imageJpegData != nil { UserDefaults.standard.set(day, forKey: freeKey) }
            uploadState = .success
        } catch {
            uploadState = .failure(error.localizedDescription)
        }
    }

    func resetUploadState() {
        uploadState = .idle
        uploadProgress = nil
    }
}
