import SwiftUI

/// V3: Datums-Trenner im Chatverlauf wie bei WhatsApp („Heute“, „Gestern“, Wochentag oder Datum) – 1:1 und Gruppen.
enum ChatDay {
    /// Beginnt mit der Nachricht an `index` ein neuer Kalendertag (oder ist sie die erste)?
    static func startsNewDay(_ times: [Int64], at index: Int, calendar: Calendar = .current) -> Bool {
        guard times.indices.contains(index) else { return false }
        guard index > 0, times[index] > 0, times[index - 1] > 0 else { return index == 0 }
        return !calendar.isDate(date(times[index]), inSameDayAs: date(times[index - 1]))
    }

    static func label(_ millis: Int64, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard millis > 0 else { return featureText("Heute", "Today") }
        let day = date(millis)
        if calendar.isDate(day, inSameDayAs: now) { return featureText("Heute", "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return featureText("Gestern", "Yesterday")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day ?? 99
        formatter.setLocalizedDateFormatFromTemplate(daysAgo < 7 ? "EEEE" : (calendar.isDate(day, equalTo: now, toGranularity: .year) ? "EEE d MMM" : "d MMM yyyy"))
        return formatter.string(from: day)
    }

    private static func date(_ millis: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(millis) / 1000) }
}

/// Dezente Pille mittig über dem ersten Beitrag eines Tages.
struct ChatDaySeparator: View {
    let millis: Int64

    var body: some View {
        Text(ChatDay.label(millis))
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.textSecondary)
            .padding(.horizontal, RVSpacing.m)
            .padding(.vertical, RVSpacing.xs)
            .background(AppColor.surfaceElevated.opacity(0.85), in: Capsule())
            .frame(maxWidth: .infinity)
            .padding(.vertical, RVSpacing.s)
            .accessibilityAddTraits(.isHeader)
    }
}
