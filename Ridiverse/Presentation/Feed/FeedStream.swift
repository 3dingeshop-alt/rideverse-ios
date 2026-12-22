import Foundation

/// Welche Liste des Feeds gerade läuft (Videos oder Beiträge). Jede merkt sich ihre eigene Reihenfolge und Stelle.
struct FeedStreamKind: Hashable {
    var following = false
    /// Reiter „Beiträge“ statt der Videos.
    var posts = false
    /// Oben im Menü gezielt gewählte Fahrzeugart; `nil` = alle.
    var category: VehicleCategory?
}

/// Reihenfolge der Videos und der Beiträge: zuerst alles aus den eigenen Fahrzeugarten, danach der Rest.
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
    /// `images`: noch nicht gezeigte Bildbeiträge für den Videofeed; `nil` im Reiter „Beiträge“.
    static func merge(ranked: [String], active: String?, byId: [String: FeedItem], fresh: [FeedItem], images: [FeedItem]?,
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
        if let images {
            let shown: [FeedItem] = ranked.prefix(frozen).compactMap { byId[$0] }
            var pool: [FeedItem] = next.filter { !$0.isVideo }
            pool += order(images.filter { preferred($0) })
            pool += order(images.filter { !preferred($0) })
            next = insertImages(pool, into: next.filter { $0.isVideo }, after: shown, preferred: preferred)
        }
        return Array(ranked.prefix(frozen)) + next.map { $0.id }
    }

    /// So viele Videos liegen mindestens zwischen zwei Bildern.
    static let videosPerImage = 20

    /// Streut sehr selten ein Bild ein; die Videos behalten ihre Reihenfolge. Übrige Bilder stehen nur unter „Beiträge“.
    /// Zwischen Videos der eigenen Fahrzeugarten kommt kein Bild einer anderen.
    static func insertImages(_ images: [FeedItem], into videos: [FeedItem], after shown: [FeedItem],
                             preferred: (FeedItem) -> Bool) -> [FeedItem] {
        var pool = images
        var since = 0
        for item in shown { since = item.isVideo ? since + 1 : 0 }
        var result: [FeedItem] = []
        for video in videos {
            result.append(video)
            since += 1
            guard since >= videosPerImage else { continue }
            let own = preferred(video)
            guard let index = pool.firstIndex(where: { !own || preferred($0) }) else { continue }
            result.append(pool.remove(at: index))
            since = 0
        }
        return result
    }
}
