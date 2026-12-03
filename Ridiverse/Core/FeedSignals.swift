import Foundation

/// Wie stark sich das Interesse an Fahrzeugkategorie und Autor verschiebt.
struct InterestDelta: Equatable {
    let category: Double
    let author: Double
}

/// Interessen-Signale der Feed-Empfehlung. Werte immer gemeinsam mit Android `FeedRanking.kt` ändern.
enum FeedSignals {
    static let like = InterestDelta(category: 4, author: 6)
    static let comment = InterestDelta(category: 3, author: 5)
    static let share = InterestDelta(category: 5, author: 7)

    /// Länger als so lange offen (z. B. App im Hintergrund) zählt höchstens als einmal zu Ende gesehen.
    private static let maxPlausibleDwell: TimeInterval = 300

    /// Am meisten zählt, ob ein Video zu Ende (oder mehrmals) gesehen wurde; schnelles Wegwischen zählt dagegen.
    /// `durationSeconds` = 0 bedeutet unbekannte Länge, dann entscheidet nur die Verweildauer.
    static func watch(dwell: TimeInterval, durationSeconds: Int) -> InterestDelta {
        let shareWatched = durationSeconds > 0 ? dwell / Double(durationSeconds) : 0
        if shareWatched >= 2 && dwell <= maxPlausibleDwell { return InterestDelta(category: 5, author: 7) }
        if shareWatched >= 1 { return InterestDelta(category: 3, author: 5) }
        if dwell < 2 { return InterestDelta(category: -2, author: -3) }
        if shareWatched >= 0.5 && dwell >= 5 { return InterestDelta(category: 1, author: 2) }
        if durationSeconds <= 0 && dwell >= 8 { return InterestDelta(category: 2, author: 3) }
        return InterestDelta(category: 0, author: 0)
    }
}
