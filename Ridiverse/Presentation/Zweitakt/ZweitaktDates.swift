import Foundation

/// Wochentag und Zeitraum-Filter für Termine. Nur Anzeige und Auswahl: Kalendertage bleiben JJJJ-MM-TT-Texte und werden
/// ohne Zeitzonenrechnung ausgewertet, damit der Tag immer stimmt (Spiegel zu Android `ZweitaktDates.kt`).
enum ZweitaktDates {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    static func date(_ iso: String) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func iso(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// „29.05.2027“ aus „2027-05-29“.
    static func german(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1]).\(parts[0])" : iso
    }

    /// „Sa“ bzw. „Sat“ für einen Kalendertag.
    static func weekday(_ iso: String) -> String? {
        guard let day = date(iso) else { return nil }
        let index = calendar.component(.weekday, from: day) - 1 // 1 = Sonntag
        let de = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        guard de.indices.contains(index) else { return nil }
        return featureText(de[index], en[index])
    }
}

/// Zeitraum-Filter neben den Art-Chips: kommendes Wochenende oder der nächste Kalendermonat.
enum ZweitaktPeriod: String, CaseIterable, Hashable {
    case weekend, nextMonth

    var title: String {
        switch self {
        case .weekend: return featureText("Dieses Wochenende", "This weekend")
        case .nextMonth: return featureText("Nächster Monat", "Next month")
        }
    }

    /// Von/bis (JJJJ-MM-TT) ab dem heutigen Tag. Ein Termin zählt, sobald er den Zeitraum berührt (auch mehrtägige).
    func range(today: String) -> ClosedRange<String>? {
        guard let day = ZweitaktDates.date(today) else { return nil }
        let calendar = ZweitaktDates.calendar
        switch self {
        case .weekend:
            let weekday = calendar.component(.weekday, from: day) // 1 = Sonntag ... 7 = Samstag
            let toSaturday = weekday == 1 ? -1 : 7 - weekday
            guard let saturday = calendar.date(byAdding: .day, value: toSaturday, to: day),
                  let sunday = calendar.date(byAdding: .day, value: 1, to: saturday) else { return nil }
            return max(ZweitaktDates.iso(saturday), today)...ZweitaktDates.iso(sunday)
        case .nextMonth:
            let parts = calendar.dateComponents([.year, .month], from: day)
            guard let year = parts.year, let month = parts.month,
                  let first = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)),
                  let last = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: first) else { return nil }
            return ZweitaktDates.iso(first)...ZweitaktDates.iso(last)
        }
    }
}

extension ZweitaktEvent {
    /// Der Termin liegt ganz oder teilweise im Zeitraum.
    func overlaps(_ range: ClosedRange<String>) -> Bool {
        startDate <= range.upperBound && (endDate ?? startDate) >= range.lowerBound
    }

    /// „Sa, 29.05.2027 · ab 10:00 Uhr“ bzw. bei mehreren Tagen „Fr, 28.05.2027 – So, 30.05.2027“.
    var detailDateText: String {
        func part(_ iso: String) -> String {
            let day: [String?] = [ZweitaktDates.weekday(iso), ZweitaktDates.german(iso)]
            return day.compactMap { $0 }.joined(separator: ", ")
        }
        var text = part(startDate)
        if let endDate, endDate != startDate { text += " – " + part(endDate) }
        if let startTime { text += " · " + featureText("ab \(startTime) Uhr", "from \(startTime)") }
        return text
    }
}
