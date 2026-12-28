import Foundation

/// Abstände der Feed-Werbung. Werte kommen aus Remote Config; Unsinniges wird auf erträgliche Grenzen gebracht.
struct FeedAdSettings: Equatable {
    var first = 8
    var every = 10
    var perDay = 8
    /// Keine feste Tagesgrenze in der App: Wie viele Anzeigen am Tag kommen, bestimmt der Server. Der Wert fängt nur Tippfehler ab.
    static let unlimitedPerDay = 1000

    init() {}

    /// Fehlende Werte (0) ergeben den Standard. `perDay` darf nicht auf 0 stehen, zum Abschalten gibt es `feed_ads_enabled`.
    init(first: Int, every: Int, perDay: Int, standard: FeedAdSettings = FeedAdSettings()) {
        self.first = first > 0 ? min(max(first, 5), 100) : standard.first
        self.every = every > 0 ? min(max(every, 5), 100) : standard.every
        self.perDay = perDay > 0 ? min(perDay, Self.unlimitedPerDay) : standard.perDay
    }
}

/// Zählt gesehene Beiträge und entscheidet, wann die nächste Anzeige fällig ist. Reine Logik, geprüft in `Tests/FeedAdPolicyChecks.swift`.
struct FeedAdPolicy {
    /// So viele Beiträge vorher wird eine Anzeige geladen, damit nie jemand darauf wartet.
    static let loadAhead = 4

    private var seen = Set<String>()
    private(set) var sinceLastAd = 0
    private(set) var adsSeen = 0

    init() {}

    /// Unter 14 (Kinder-Modus), unbekanntes Alter und Plus: keine Werbung.
    static func isEligible(isPlus: Bool, isChildOrUnknown: Bool) -> Bool { !isPlus && !isChildOrUnknown }

    /// Zurückblättern zählt nicht noch einmal.
    /// - Returns: `true`, wenn dieser Beitrag zum ersten Mal gezeigt wird.
    @discardableResult
    mutating func itemSeen(_ id: String) -> Bool {
        guard seen.insert(id).inserted else { return false }
        sinceLastAd += 1
        return true
    }

    mutating func adSeen() {
        sinceLastAd = 0
        adsSeen += 1
    }

    private func gap(_ settings: FeedAdSettings) -> Int { adsSeen == 0 ? settings.first : settings.every }

    func shouldLoad(_ settings: FeedAdSettings, shownToday: Int) -> Bool {
        shownToday < settings.perDay && sinceLastAd >= gap(settings) - Self.loadAhead
    }

    /// true auf dem vorletzten Beitrag: Die Anzeige kommt hinter den nächsten, die gezeigte Seite verschiebt sich dadurch nie.
    func shouldPlace(_ settings: FeedAdSettings, shownToday: Int) -> Bool {
        shownToday < settings.perDay && sinceLastAd >= gap(settings) - 1
    }
}
