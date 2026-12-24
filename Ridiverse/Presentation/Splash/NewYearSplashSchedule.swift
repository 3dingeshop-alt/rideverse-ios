import Foundation

/// Wann die Jahreswechsel-Startanimation läuft. Reine Funktion ohne UI, geprüft in `Tests/NewYearSplashChecks.swift`.
enum NewYearSplashSchedule {
    enum Day: Equatable {
        /// 31.12.2026
        case eve
        /// 01.01.2027
        case newYear
    }

    /// Immer gregorianisch gerechnet (auch bei anderem Gerätekalender), aber in der Zeitzone des Geräts.
    static func day(for date: Date, timeZone: TimeZone = .current) -> Day? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        switch (parts.year, parts.month, parts.day) {
        case (2026?, 12?, 31?): return .eve
        case (2027?, 1?, 1?): return .newYear
        default: return nil
        }
    }
}
