import Foundation

/// Bewegung gegenüber dem letzten Tag, an dem die Liste auf diesem Gerät geöffnet wurde.
enum RankChange: Equatable { case unknown, new, same, up(Int), down(Int) }

struct WeeklyTopEntry: Identifiable, Equatable {
    let video: ShortVideo
    let rank: Int
    let change: RankChange
    var id: String { video.id }
}

/// „Top der Woche“: die Videos der letzten sieben Tage mit den meisten Likes. Gezählt wird nur, was der Server führt.
/// Wer teilnimmt, bestimmt ab V15.1 der Server; die Berechnung auf dem Gerät ist nur der Rückfall.
enum WeeklyTop {
    static let places = 10
    /// Eindeutiger Nutzername des offiziellen Kontos (wie `functions/official-follow.js`); es und Admin-Konten nehmen nie teil.
    static let officialUsername = "rideverse"

    /// Ohne Like kein Platz; bei Gleichstand zählen die Aufrufe, danach das ältere Video. Werbevideos nehmen nicht teil.
    static func ranked(_ videos: [ShortVideo]) -> [ShortVideo] {
        videos.filter { $0.likeCount > 0 && !$0.isSponsored && !$0.isHiddenByModerator }.sorted { first, second in
            if first.likeCount != second.likeCount { return first.likeCount > second.likeCount }
            if first.viewCount != second.viewCount { return first.viewCount > second.viewCount }
            return first.createdAtEpochMillis < second.createdAtEpochMillis
        }
    }

    static func change(rank: Int, before: Int?, hasHistory: Bool) -> RankChange {
        guard hasHistory else { return .unknown }
        guard let before else { return .new }
        if before == rank { return .same }
        return before > rank ? .up(before - rank) : .down(rank - before)
    }

    /// Likes, die bis zum nächstbesseren Platz fehlen.
    static func likesToClimb(_ ranked: [ShortVideo], index: Int) -> Int? {
        guard index > 0, ranked.indices.contains(index) else { return nil }
        return ranked[index - 1].likeCount - ranked[index].likeCount + 1
    }
}

/// Merkt sich je Konto die Plätze des vorigen Tages, nur auf diesem Gerät.
struct WeeklyTopMemory {
    private let uid: String
    private var defaults: UserDefaults { .standard }
    init(uid: String) { self.uid = uid }
    private func key(_ name: String) -> String { "weekly_top_\(name)_\(uid)" }

    static var today: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    var openedToday: Bool { defaults.string(forKey: key("day")) == Self.today }
    /// Beim ersten Öffnen eines neuen Tages rücken die zuletzt gesehenen Plätze zum Vergleichsstand auf.
    var before: [String: Int]? {
        defaults.dictionary(forKey: key(openedToday ? "before" : "latest")) as? [String: Int]
    }

    func save(_ ranks: [String: Int]) {
        if !openedToday {
            if let latest = defaults.dictionary(forKey: key("latest")) { defaults.set(latest, forKey: key("before")) }
            defaults.set(Self.today, forKey: key("day"))
        }
        defaults.set(ranks, forKey: key("latest"))
    }
}

@MainActor
final class WeeklyTopStore: ObservableObject {
    struct Own: Equatable { let rank: Int; let likesToClimb: Int?; let video: ShortVideo }
    @Published private(set) var entries: [WeeklyTopEntry] = []
    @Published private(set) var own: Own?
    @Published private(set) var isLoading = true
    @Published private(set) var failed = false
    private let repo = FeedRepository()
    /// Letzte Antwort des Servers, damit die Liste beim erneuten Öffnen sofort dasteht.
    private static var lastServerList: (uid: String, videos: [ShortVideo])?
    /// Beim Öffnen als entfernt erkannt; die Server-Liste kann sie noch einige Minuten enthalten.
    private var gone = Set<String>()

    /// `comparesDays`: nur ohne Kategoriefilter, sonst wären die Plätze nicht vergleichbar.
    func load(uid: String, comparesDays: Bool, isVisible: (ShortVideo) -> Bool) async {
        isLoading = true
        defer { isLoading = false }
        let memory = WeeklyTopMemory(uid: uid)
        let before = comparesDays ? memory.before : nil
        let removed = gone
        let listed: (ShortVideo) -> Bool = { !removed.contains($0.id) }
        if entries.isEmpty, let last = Self.lastServerList, last.uid == uid {
            show(last.videos.filter { listed($0) && isVisible($0) }, uid: uid, before: before)
        }
        if let videos = try? await repo.getWeeklyTopFromServer() {
            Self.lastServerList = (uid, videos)
            let ranks = show(videos.filter { listed($0) && isVisible($0) }, uid: uid, before: before)
            failed = false
            if comparesDays { memory.save(ranks) }
            return
        }
        // Rückfall, solange die Server-Funktion fehlt oder nicht erreichbar ist: Berechnung auf dem Gerät.
        // Ohne die offiziellen Konten lieber keine Liste als eine mit ihnen.
        guard let official = try? await repo.officialAccountUids() else { failed = entries.isEmpty; return }
        if entries.isEmpty, let stored = try? await repo.getVideosOfWeek(source: .cache) {
            show(stored.filter { !official.contains($0.authorUid) && listed($0) && isVisible($0) }, uid: uid, before: before)
        }
        do {
            let videos = try await repo.getVideosOfWeek()
            let ranks = show(videos.filter { !official.contains($0.authorUid) && listed($0) && isVisible($0) }, uid: uid, before: before)
            failed = false
            if comparesDays { memory.save(ranks) }
        } catch { failed = entries.isEmpty }
    }

    /// Stand zum Öffnen (mit eigenem Like). nil: gelöscht oder ausgeblendet. Ohne Verbindung der Stand aus der Liste.
    func current(_ video: ShortVideo) async -> ShortVideo? {
        do {
            if let fresh = try await repo.getPublicShort(id: video.id), !fresh.isHiddenByModerator { return fresh }
            gone.insert(video.id)
            return nil
        } catch { return video }
    }

    @discardableResult
    private func show(_ videos: [ShortVideo], uid: String, before: [String: Int]?) -> [String: Int] {
        let ranked = WeeklyTop.ranked(videos)
        entries = ranked.prefix(WeeklyTop.places).enumerated().map { index, video in
            WeeklyTopEntry(video: video, rank: index + 1, change: WeeklyTop.change(rank: index + 1, before: before?[video.id], hasHistory: before != nil))
        }
        own = ranked.firstIndex { $0.authorUid == uid }.map { Own(rank: $0 + 1, likesToClimb: WeeklyTop.likesToClimb(ranked, index: $0), video: ranked[$0]) }
        return Dictionary(ranked.enumerated().map { ($0.element.id, $0.offset + 1) }, uniquingKeysWith: { first, _ in first })
    }
}
