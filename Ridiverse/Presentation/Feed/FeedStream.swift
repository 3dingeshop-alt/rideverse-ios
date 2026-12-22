import Foundation

/// Welche Fassung des gemeinsamen Feeds gerade läuft. Jede merkt sich ihre eigene Reihenfolge und Stelle.
struct FeedStreamKind: Hashable {
    var following = false
    /// Oben im Menü gezielt gewählte Fahrzeugart; `nil` = alle.
    var category: VehicleCategory?
}

/// Reihenfolge des gemeinsamen Feeds (Videos und Beiträge): zuerst alles aus den eigenen Fahrzeugarten, danach der Rest.
/// Bereits Gesehenes, die laufende und die nächste Seite bleiben immer stehen, damit der Pager beim Nachladen nicht springt.
enum FeedStreamOrder {
    /// So viele Einträge vom Anfang sind fest: bis zur laufenden Seite plus die nächste sichtbare.
    static func frozenCount(_ ranked: [String], active: String?, isShown: (String) -> Bool) -> Int {
        guard let active, let index = ranked.firstIndex(of: active) else { return 0 }
        var count = index + 1
        while count < ranked.count {
            let shown = isShown(ranked[count])
            count += 1
            if shown { break }
        }
        return count
    }

    /// Fügt neue Inhalte ein. `first`: eigene, gerade veröffentlichte Inhalte kommen direkt als Nächstes.
    static func merge(ranked: [String], active: String?, byId: [String: FeedItem], fresh: [FeedItem],
                      first: (FeedItem) -> Bool, preferred: (FeedItem) -> Bool, order: ([FeedItem]) -> [FeedItem]) -> [String] {
        let frozen = frozenCount(ranked, active: active, isShown: { byId[$0] != nil })
        let waiting: [FeedItem] = ranked.dropFirst(frozen).compactMap { byId[$0] }
        let mine: [FeedItem] = fresh.filter { first($0) }.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
        let others: [FeedItem] = fresh.filter { !first($0) }
        var next: [FeedItem] = waiting.filter { preferred($0) }
        next += order(others.filter { preferred($0) })
        next += waiting.filter { !preferred($0) }
        next += order(others.filter { !preferred($0) })
        let shownFrozen: [FeedItem] = ranked.prefix(frozen).compactMap { byId[$0] }
        return Array(ranked.prefix(frozen)) + (mine + spacePosts(next, after: shownFrozen)).map { $0.id }
    }

    /// So viele Videos liegen mindestens zwischen zwei Bildern/Beiträgen.
    static let videosPerPost = 8

    /// Bilder und Beiträge kommen nur selten; die Videos behalten ihre Reihenfolge. Sind keine Videos mehr da, folgt der Rest.
    static func spacePosts(_ items: [FeedItem], after shown: [FeedItem]) -> [FeedItem] {
        let videos = items.filter { $0.isVideo }
        let posts = items.filter { !$0.isVideo }
        var since = shown.reversed().prefix { $0.isVideo }.count
        var result: [FeedItem] = []
        var nextPost = 0
        for video in videos {
            result.append(video)
            since += 1
            if since >= videosPerPost, nextPost < posts.count {
                result.append(posts[nextPost])
                nextPost += 1
                since = 0
            }
        }
        result.append(contentsOf: posts.dropFirst(nextPost))
        return result
    }
}
