import Foundation

/// Jahresrückblick aus dem Fortschritt auf dem Gerät (`RideProgress`). Nichts wird übertragen.
struct YearReview: Equatable {
    /// So viele Fahrtage braucht es für eine teilbare Karte.
    static let minimumRideDays = 3

    let year: Int
    var meters: Double = 0
    var rideDays = 0
    /// Nur gesetzt, wenn alle gezählten Fahrten aus diesem Jahr stammen (es gibt keinen Fahrtenzähler je Jahr).
    var rides: Int?
    /// Januar bis Dezember.
    var monthMeters = [Double](repeating: 0, count: 12)
    var longestDayMeters: Double = 0
    /// Längste Folge von Wochen mit mindestens einer Fahrt innerhalb des Jahres.
    var longestStreakWeeks = 0

    var isShareable: Bool { rideDays >= Self.minimumRideDays }
    var activeMonths: Int { monthMeters.filter { $0 > 0 }.count }
    /// 0 = Januar.
    var bestMonth: Int? { meters > 0 ? monthMeters.indices.max { monthMeters[$0] < monthMeters[$1] } : nil }

    /// Sichtbar im Dezember (laufendes Jahr) und im Januar (Vorjahr).
    static func reviewYear(for date: Date = Date()) -> Int? {
        let parts = RideProgress.calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return nil }
        if month == 12 { return year }
        return month == 1 ? year - 1 : nil
    }

    static func make(year: Int, progress: RideProgress) -> YearReview {
        var review = YearReview(year: year)
        let calendar = RideProgress.calendar
        var weeks = Set<Date>()
        var onlyThisYear = true
        for (key, meters) in progress.dayMeters where meters > 0 {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, parts[0] == year, (1...12).contains(parts[1]),
                  let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else {
                onlyThisYear = false
                continue
            }
            review.meters += meters
            review.rideDays += 1
            review.monthMeters[parts[1] - 1] += meters
            review.longestDayMeters = max(review.longestDayMeters, meters)
            weeks.insert(RideProgress.weekStart(day))
        }
        if onlyThisYear && progress.rideCount > 0 { review.rides = progress.rideCount }
        var streak = 0
        var previous: Date?
        for week in weeks.sorted() {
            let follows = previous.map { calendar.dateComponents([.day], from: $0, to: week).day == 7 } ?? false
            streak = follows ? streak + 1 : 1
            review.longestStreakWeeks = max(review.longestStreakWeeks, streak)
            previous = week
        }
        return review
    }
}
