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

/// Datum wie ein Abreißkalender: Monat im farbigen Streifen, darunter groß der Tag.
struct ZweitaktDateTile: View {
    let event: ZweitaktEvent
    var width: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            Text(event.monthShort).font(.caption.weight(.heavy)).tracking(1)
                .foregroundColor(AppColor.onBrand)
                .frame(width: width, height: 22)
                .background(AppColor.pulse)
            Text(event.dayNumber).font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundColor(AppColor.textPrimary)
                .frame(width: width, height: 40)
                .background(AppColor.surfaceRaised)
        }
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }
}

/// Terminkarte: mit Foto großes Titelbild, darunter Datum, Ort, Name und die wichtigsten Angaben als Marken.
struct ZweitaktEventRow: View {
    let event: ZweitaktEvent
    let distanceKm: Int?

    private var cover: URL? { event.photoList.first.flatMap { URL(string: $0.vorschauUrl) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover {
                // Die Größe kommt von der leeren Fläche, damit ein breites Foto die Karte nicht breiter macht.
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 132)
                    .overlay {
                        CachedAsyncImage(url: cover) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceRaised }
                        }
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: RVSpacing.m) {
                ZweitaktDateTile(event: event)
                VStack(alignment: .leading, spacing: 2) {
                    if let soon = ZweitaktCountdown.text(startDate: event.startDate) {
                        Text(soon.uppercased()).font(.caption2.weight(.heavy)).foregroundColor(AppColor.accent)
                    }
                    // Lange Ortsnamen (z. B. „Hohenstein-Ernstthal“) bekommen zwei Zeilen statt abgeschnitten zu werden.
                    Text(event.ort.isEmpty ? event.name : event.ort)
                        .font(.headline.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(2).minimumScaleFactor(0.85)
                    Text(event.name).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                ZweitaktStarButton(eventId: event.id).padding(.top, -6).padding(.trailing, -6)
            }
            .padding(RVSpacing.m)
            if distanceKm != nil || !event.weatherDays.isEmpty || event.crowdTitle != nil {
                HStack(spacing: RVSpacing.s) {
                    if let distanceKm { mark { Label("ca. \(distanceKm) km", systemImage: "location.fill") } }
                    if let day = event.weatherDays.first { mark { ZweitaktWeatherChip(day: day) } }
                    if let crowd = event.crowdTitle { mark { Label(crowd, systemImage: "person.3.fill") } }
                }
                .padding(.horizontal, RVSpacing.m)
                .padding(.bottom, RVSpacing.m)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .contentShape(Rectangle())
    }

    private func mark<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
            .background(AppColor.surfaceRaised, in: Capsule())
    }
}
