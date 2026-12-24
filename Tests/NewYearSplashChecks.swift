import Foundation

@main struct NewYearSplashChecks {
    static func main() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        func result(_ value: Date) -> NewYearSplashSchedule.Day? { NewYearSplashSchedule.day(for: value, timeZone: berlin) }

        precondition(result(date(2026, 12, 30, 23, 59)) == nil)
        precondition(result(date(2026, 12, 31, 0, 0)) == .eve)
        precondition(result(date(2026, 12, 31, 23, 59)) == .eve)
        precondition(result(date(2027, 1, 1, 0, 0)) == .newYear)
        precondition(result(date(2027, 1, 1, 23, 59)) == .newYear)
        precondition(result(date(2027, 1, 2, 0, 0)) == nil)
        precondition(result(date(2025, 12, 31, 12, 0)) == nil)
        precondition(result(date(2027, 12, 31, 12, 0)) == nil)
        precondition(result(date(2028, 1, 1, 12, 0)) == nil)
        // Lokales Gerätedatum: 31.12. 23:30 UTC ist in Berlin schon Neujahr.
        let utcEvening = date(2027, 1, 1, 0, 30)
        precondition(NewYearSplashSchedule.day(for: utcEvening, timeZone: TimeZone(identifier: "UTC")!) == .eve)
        precondition(result(utcEvening) == .newYear)
        print("Passed new year splash date checks")
    }
}
