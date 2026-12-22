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
        var next: [FeedItem] = mine
        next += waiting.filter { preferred($0) }
        next += order(others.filter { preferred($0) })
        next += waiting.filter { !preferred($0) }
        next += order(others.filter { !preferred($0) })
        return Array(ranked.prefix(frozen)) + next.map { $0.id }
    }
}
