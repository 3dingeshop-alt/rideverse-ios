import SwiftUI

/// Ein Abschnitt der Terminliste: „Diese Woche“ (vor dem Wochenende), „Dieses Wochenende“, danach je ein Kalendermonat.
struct ZweitaktSection: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    var events: [ZweitaktEvent]

    /// Erwartet eine nach Datum sortierte Liste. Mehrtägige Treffen, die das Wochenende berühren, stehen beim Wochenende.
    static func group(_ events: [ZweitaktEvent], today: String = ZweitaktFetcher.todayISO()) -> [ZweitaktSection] {
        guard let weekend = ZweitaktPeriod.weekend.range(today: today) else { return months(events) }
        let onWeekend = events.filter { $0.overlaps(weekend) }
        let before = events.filter { !$0.overlaps(weekend) && $0.startDate < weekend.lowerBound }
        let later = events.filter { $0.startDate > weekend.upperBound }
        var sections: [ZweitaktSection] = []
        if !before.isEmpty {
            sections.append(ZweitaktSection(id: "week", title: featureText("Diese Woche", "This week"), subtitle: nil, events: before))
        }
        if !onWeekend.isEmpty {
            sections.append(ZweitaktSection(id: "weekend", title: ZweitaktPeriod.weekend.title,
                                            subtitle: ZweitaktDates.shortRange(weekend.lowerBound, weekend.upperBound), events: onWeekend))
        }
        return sections + months(later)
    }

    private static func months(_ events: [ZweitaktEvent]) -> [ZweitaktSection] {
        var sections: [ZweitaktSection] = []
        for event in events {
            let key = String(event.startDate.prefix(7))
            if let last = sections.indices.last, sections[last].id == key {
                sections[last].events.append(event)
            } else {
                sections.append(ZweitaktSection(id: key, title: ZweitaktDates.monthTitle(key), subtitle: nil, events: [event]))
            }
        }
        return sections
    }
}

/// „heute“, „morgen“, „in 5 Tagen“, „läuft gerade“ – gerechnet in deutschen Kalendertagen, unabhängig von der Zeitzone des Geräts.
enum ZweitaktCountdown {
    /// `limit`: weiter entfernte Termine bekommen keinen Countdown (nil = immer).
    static func text(_ event: ZweitaktEvent, limit: Int? = 14, today: String = ZweitaktFetcher.todayISO()) -> String? {
        guard let days = ZweitaktDates.days(from: today, to: event.startDate) else { return nil }
        if days < 0 {
            return (event.endDate ?? event.startDate) >= today ? featureText("läuft gerade", "on now") : featureText("vorbei", "over")
        }
        if days == 0 { return featureText("heute", "today") }
        if days == 1 { return featureText("morgen", "tomorrow") }
        if let limit, days > limit { return nil }
        return featureText("in \(days) Tagen", "in \(days) days")
    }
}

/// Datum wie ein Abreißkalender: Monat im farbigen Streifen, groß der Tag, darunter der Wochentag (mehrtägig „Fr–So“).
/// Wächst mit der Textgröße des Systems (höchstens 1,5-fach). Für VoiceOver steht das Datum im Text daneben.
struct ZweitaktDateTile: View {
    let event: ZweitaktEvent
    var width: CGFloat = 60
    @ScaledMetric(relativeTo: .title2) private var scaledBase: CGFloat = 60

    private var factor: CGFloat { min(max(scaledBase / 60, 0.9), 1.5) }
    private var tileWidth: CGFloat { width * factor }

    var body: some View {
        VStack(spacing: 0) {
            Text(event.monthLabel).font(.system(size: 12 * factor, weight: .heavy)).tracking(1)
                .foregroundColor(AppColor.onBrand)
                .frame(width: tileWidth, height: 22 * factor)
                .background(AppColor.pulse)
            VStack(spacing: 0) {
                Text(event.dayNumber).font(.system(size: 26 * factor, weight: .heavy, design: .rounded))
                    .foregroundColor(AppColor.textPrimary)
                if let weekday = event.weekdayLabel {
                    Text(weekday).font(.system(size: 12 * factor, weight: .bold))
                        .foregroundColor(AppColor.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.vertical, RVSpacing.xs)
            .frame(width: tileWidth)
            .background(AppColor.surfaceRaised)
        }
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Terminkarte: mit Foto großes Titelbild samt Countdown und Stern, darunter Datumsblock, Ort, Name und Zeit, dann das Wetter als
/// eigene Zeile und die übrigen Angaben als Marken.
struct ZweitaktEventRow: View {
    let event: ZweitaktEvent
    let distanceKm: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var cover: URL? { event.photoList.first.flatMap { URL(string: $0.vorschauUrl) } }
    /// Bei sehr großer Schrift steht der Text unter dem Datumsblock und wird nicht begrenzt.
    private var isLargeText: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover { coverImage(cover) }
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                if isLargeText { stackedHeader } else { compactHeader }
                if !event.weatherDays.isEmpty { ZweitaktWeatherStrip(days: event.weatherDays) }
                if hasMarks { markRow }
            }
            .padding(RVSpacing.m)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 1) }
        .contentShape(Rectangle())
    }

    private var compactHeader: some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            ZweitaktDateTile(event: event)
            texts
            Spacer(minLength: 0)
            if cover == nil { star }
        }
    }

    private var stackedHeader: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            HStack(alignment: .top) {
                ZweitaktDateTile(event: event)
                Spacer(minLength: 0)
                if cover == nil { star }
            }
            texts
        }
    }

    private var star: some View {
        ZweitaktStarButton(eventId: event.id).padding(.top, -RVSpacing.s).padding(.trailing, -RVSpacing.s)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            if cover == nil, let soon = ZweitaktCountdown.text(event) {
                Text(soon.uppercased()).font(.caption2.weight(.heavy)).foregroundColor(AppColor.accent)
            }
            // Lange Ortsnamen (z. B. „Hohenstein-Ernstthal“) bekommen zwei Zeilen statt abgeschnitten zu werden.
            Text(event.ort.isEmpty ? event.name : event.ort)
                .font(.headline.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                .lineLimit(isLargeText ? nil : 2).minimumScaleFactor(0.85)
            if !event.ort.isEmpty {
                Text(event.name).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    .lineLimit(isLargeText ? nil : 2)
            }
            Text(event.rowDateText)
                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    private func coverImage(_ url: URL) -> some View {
        // Die Größe kommt von der leeren Fläche, damit ein breites Foto die Karte nicht breiter macht.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 172)
            .overlay {
                CachedAsyncImage(url: url, maxPixels: 1080) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { RVImagePlaceholder(icon: "calendar") }
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                if let soon = ZweitaktCountdown.text(event) {
                    Text(soon).font(.caption.weight(.heavy)).foregroundColor(AppColor.onBrand)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 6)
                        .background(AppColor.pulse, in: Capsule())
                        .padding(RVSpacing.m)
                }
            }
            .overlay(alignment: .topTrailing) {
                ZweitaktStarButton(eventId: event.id)
                    .background(.ultraThinMaterial, in: Circle())
                    .padding(RVSpacing.s)
            }
    }

    // MARK: Marken

    private var hasMarks: Bool {
        distanceKm != nil || event.typeSymbol != nil || event.crowdTitle != nil
    }

    /// Nebeneinander, solange alles passt; sonst untereinander (kleine Geräte, große Schrift, lange Beschriftung).
    private var markRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: RVSpacing.s) { marks }
            VStack(alignment: .leading, spacing: RVSpacing.xs) { marks }
        }
    }

    @ViewBuilder private var marks: some View {
        if let distanceKm {
            mark { Label(featureText("ca. \(distanceKm) km", "approx. \(distanceKm) km"), systemImage: "location.fill") }
        }
        if let symbol = event.typeSymbol { mark { Label(event.typeLabel, systemImage: symbol) } }
        if let crowd = event.crowdTitle { mark { Label(crowd, systemImage: "person.3.fill") } }
    }

    private func mark<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.textSecondary)
            .lineLimit(2)
            .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
            .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }
}
