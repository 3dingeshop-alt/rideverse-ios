import SwiftUI

/// Ein Monat der Terminliste.
struct ZweitaktMonth: Identifiable {
    let id: String
    let title: String
    var events: [ZweitaktEvent]

    /// Aufeinanderfolgende Termine desselben Monats zusammenfassen (die Liste ist schon nach Datum sortiert).
    static func group(_ events: [ZweitaktEvent]) -> [ZweitaktMonth] {
        events.reduce(into: []) { months, event in
            let key = String(event.startDate.prefix(7))
            if months.last?.id == key { months[months.count - 1].events.append(event) }
            else { months.append(ZweitaktMonth(id: key, title: title(key), events: [event])) }
        }
    }

    private static func title(_ key: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM"
        guard let date = parser.date(from: key) else { return key }
        return date.formatted(.dateTime.month(.wide).year())
    }
}

/// „heute“, „morgen“, „in 5 Tagen“ – nur für die nächsten zwei Wochen.
enum ZweitaktCountdown {
    static func text(startDate: String, today: Date = Date()) -> String? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(startDate.prefix(10))) else { return nil }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day ?? -1
        switch days {
        case 0: return featureText("heute", "today")
        case 1: return featureText("morgen", "tomorrow")
        case 2...14: return featureText("in \(days) Tagen", "in \(days) days")
        default: return nil
        }
    }
}

/// Terminzeile: Datumskachel, Ort groß, Name und Entfernung, Vorschaubild rechts.
struct ZweitaktEventRow: View {
    let event: ZweitaktEvent
    let distanceKm: Int?

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            VStack(spacing: 0) {
                Text(event.dayNumber).font(.system(size: 28, weight: .heavy, design: .rounded))
                Text(event.monthShort).font(.caption.weight(.heavy)).tracking(1)
            }
            .foregroundColor(AppColor.onBrand)
            .frame(width: 62, height: 66)
            .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                if let soon = ZweitaktCountdown.text(startDate: event.startDate) {
                    Text(soon.uppercased()).font(.caption2.weight(.heavy)).foregroundColor(AppColor.accent)
                }
                HStack(alignment: .top, spacing: RVSpacing.xs) {
                    // Lange Ortsnamen (z. B. „Hohenstein-Ernstthal“) bekommen zwei Zeilen statt abgeschnitten zu werden.
                    Text(event.ort.isEmpty ? event.name : event.ort)
                        .font(.headline.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(2).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    ZweitaktStarButton(eventId: event.id).padding(.top, -8).padding(.trailing, -8)
                }
                Text(event.name).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(2)
                HStack(spacing: RVSpacing.s) {
                    if let distanceKm { Text("ca. \(distanceKm) km") }
                    if let day = event.weatherDays.first { ZweitaktWeatherChip(day: day) }
                    if let crowd = event.crowdTitle { Label(crowd, systemImage: "person.3.fill").foregroundColor(AppColor.accent) }
                }
                .font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            if let photo = event.photoList.first, let url = URL(string: photo.vorschauUrl) {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceRaised }
                }
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                .accessibilityHidden(true)
            }
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .contentShape(Rectangle())
    }
}
