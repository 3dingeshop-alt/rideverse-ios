import WidgetKit
import SwiftUI

/// Startbildschirm-Widgets (Entwürfe vom 25.11.2026): SOS, Freunde einladen, Zweitaktkalender, 2-Takt-Mischung.
/// Die Fahrt-Anzeige bleibt die Live Activity `RideStatusWidget`. Android-Spiegel: später (braucht Jetpack Glance).
/// Widgets laufen in einer eigenen Erweiterung ohne Zugriff auf die Farbwelt der App; Farben sind daher fest.
/// Garage, Meldungen und Fahrt-Status brauchen Daten aus der App (App Group) und sind noch nicht dabei.
@main struct RideVerseWidgets: WidgetBundle {
    var body: some Widget {
        RideStatusWidget()
        SOSCountdownWidget()
        SOSWidget()
        InviteWidget()
        ZweitaktWidget()
        MixWidget()
    }
}

// MARK: - Gemeinsames

private enum WP {
    static let ground = Color(red: 0.027, green: 0.031, blue: 0.047)
    static let card = Color(red: 0.106, green: 0.118, blue: 0.165)
    static let lime = Color(red: 0.77, green: 1.0, blue: 0.24)
    static let mint = Color(red: 0.455, green: 0.937, blue: 0.725)
    static let red = Color(red: 1.0, green: 0.29, blue: 0.36)
    static let mute = Color(red: 0.6, green: 0.63, blue: 0.66)
    static let orange = Color(red: 1.0, green: 0.29, blue: 0.11)
    static let onOrange = Color(red: 0.1, green: 0.04, blue: 0.0)
    static var background: LinearGradient { LinearGradient(colors: [card, ground], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

private extension View {
    /// Widget-Hintergrund: ab iOS 17 Pflicht über `containerBackground`, davor ein normaler Hintergrund.
    @ViewBuilder func widgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { WP.background }
        } else {
            background(WP.background)
        }
    }
}

/// Das echte App-Symbol (Asset „AppLogo“) mit abgerundeten Ecken.
private struct AppLogo: View {
    var size: CGFloat = 22
    var body: some View {
        Image("AppLogo").resizable().scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

private struct WidgetHeader: View {
    let title: String
    var tint: Color = WP.mute
    var body: some View {
        HStack(spacing: 6) {
            AppLogo()
            Text(title).font(.system(size: 11, weight: .bold)).foregroundColor(tint).textCase(.uppercase).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

private struct StaticEntry: TimelineEntry { let date: Date }

/// Anzeige ohne Daten: ein Eintrag, nie neu laden.
private struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticEntry { StaticEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (StaticEntry) -> Void) { completion(StaticEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticEntry>) -> Void) {
        completion(Timeline(entries: [StaticEntry(date: Date())], policy: .never))
    }
}

// MARK: - SOS

struct SOSWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RideVerseSOSWidget", provider: StaticProvider()) { _ in
            VStack(spacing: 6) {
                WidgetHeader(title: "SOS")
                Spacer(minLength: 0)
                ZStack {
                    Circle().fill(WP.red.opacity(0.18)).frame(width: 92, height: 92)
                    Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.48, blue: 0.53), WP.red], startPoint: .top, endPoint: .bottom)).frame(width: 74, height: 74)
                    Text("SOS").font(.system(size: 26, weight: .black)).foregroundColor(.white)
                }
                Spacer(minLength: 0)
                Text("Öffnet den SOS-Bereich").font(.system(size: 9)).foregroundColor(WP.mute)
            }
            .widgetURL(URL(string: "rideverse://sos"))
            .widgetBackground()
        }
        .configurationDisplayName("SOS")
        .description("Öffnet direkt den SOS-Bereich von RideVerse.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Freunde einladen

struct InviteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RideVerseInviteWidget", provider: StaticProvider()) { _ in
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(title: "Einladen")
                Spacer(minLength: 0)
                Text("Freunde einladen.").font(.system(size: 17, weight: .heavy)).foregroundColor(.white)
                Text("Ihr beide bekommt 24 Stunden Plus.").font(.system(size: 12, weight: .semibold)).foregroundColor(WP.lime)
                Spacer(minLength: 0)
                Text("Link teilen")
                    .font(.system(size: 13, weight: .heavy)).foregroundColor(WP.ground)
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
                    .background(LinearGradient(colors: [WP.lime, WP.mint], startPoint: .leading, endPoint: .trailing), in: Capsule())
            }
            .widgetURL(URL(string: "rideverse://invite"))
            .widgetBackground()
        }
        .configurationDisplayName("Freunde einladen")
        .description("Öffnet „Freunde einladen“ mit deinem Link.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Zweitaktkalender

private struct ZweitaktEntry: TimelineEntry {
    let date: Date
    let events: [ZweitaktEvent]
    let failed: Bool
}

private struct ZweitaktProvider: TimelineProvider {
    static let sample: [ZweitaktEvent] = [
        ("lengenfeld", "LT Wintertreffen TuBa", "2027-01-23", "Lengenfeld"),
        ("pulsnitz", "Saisoneröffnung-Ausfahrt", "2027-03-21", "Pulsnitz"),
        ("niederboesa", "Anknattern Niederbösa", "2027-04-10", "Niederbösa"),
    ].map { ZweitaktEvent(id: $0.0, name: $0.1, startDate: $0.2, endDate: nil, startTime: nil, ort: $0.3, adresse: "", plz: "", bundesland: "", lat: nil, lng: nil, typ: "treffen", eintritt: "unbekannt", preis: nil, camping: false, status: "bestaetigt", beschreibung: "") }

    func placeholder(in context: Context) -> ZweitaktEntry { ZweitaktEntry(date: Date(), events: Self.sample, failed: false) }
    func getSnapshot(in context: Context, completion: @escaping (ZweitaktEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ZweitaktEntry>) -> Void) {
        Task {
            let feed = try? await ZweitaktFetcher.load()
            let today = ZweitaktFetcher.todayISO()
            let upcoming = (feed?.events ?? []).filter { ($0.endDate ?? $0.startDate) >= today }
            let entry = ZweitaktEntry(date: Date(), events: Array(upcoming.prefix(3)), failed: feed == nil)
            // Neue Termine kommen täglich dazu: alle 3 Stunden neu laden, bei einem Fehler früher.
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(feed == nil ? 1800 : 3 * 3600))))
        }
    }
}

private struct ZweitaktDateTile: View {
    let event: ZweitaktEvent
    var size: CGFloat = 46
    var body: some View {
        VStack(spacing: 0) {
            Text(event.dayNumber).font(.system(size: size * 0.44, weight: .heavy, design: .rounded))
            Text(event.monthShort).font(.system(size: size * 0.21, weight: .heavy))
        }
        .foregroundColor(WP.onOrange)
        .frame(width: size, height: size)
        .background(WP.orange, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

private struct ZweitaktWidgetView: View {
    let entry: ZweitaktEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 5) {
            WidgetHeader(title: "Zweitaktkalender", tint: WP.orange)
            if entry.events.isEmpty {
                Spacer(minLength: 0)
                Text(entry.failed ? "Termine konnten nicht geladen werden." : "Keine kommenden Termine.")
                    .font(.system(size: 12)).foregroundColor(WP.mute)
                Spacer(minLength: 0)
            } else if family == .systemSmall, let first = entry.events.first {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    ZweitaktDateTile(event: first, size: 44)
                    Text(first.ort.isEmpty ? first.name : first.ort.uppercased())
                        .font(.system(size: 14, weight: .heavy)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.7)
                }
                Text(first.name).font(.system(size: 11)).foregroundColor(WP.mute).lineLimit(2)
                Spacer(minLength: 0)
            } else {
                // Mittlere Größe hat nur ~125 pt Platz unter der Kopfzeile: drei kompakte Zeilen statt dreier großer Kacheln.
                ForEach(entry.events.prefix(3)) { event in
                    HStack(spacing: 8) {
                        ZweitaktDateTile(event: event, size: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(event.ort.isEmpty ? event.name : event.ort.uppercased())
                                .font(.system(size: 13, weight: .heavy)).foregroundColor(.white).lineLimit(1)
                            Text(event.name).font(.system(size: 10)).foregroundColor(WP.mute).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(URL(string: "rideverse://zweitakt"))
        .widgetBackground()
    }
}

struct ZweitaktWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RideVerseZweitaktWidget", provider: ZweitaktProvider()) { entry in
            ZweitaktWidgetView(entry: entry)
        }
        .configurationDisplayName("Zweitaktkalender")
        .description("Die nächsten Simson-Treffen und Ausfahrten. Termine von Zweitaktkalender.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 2-Takt-Mischung

private struct MixWidgetView: View {
    @Environment(\.widgetFamily) private var family

    /// Ölmenge in ml für [liter] Benzin bei Mischung 1:[ratio], auf 5 ml gerundet.
    private func oil(_ liter: Int, _ ratio: Int) -> Int { Int((Double(liter) * 1000 / Double(ratio) / 5).rounded()) * 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(title: "2-Takt-Mischung")
            if family == .systemSmall {
                Spacer(minLength: 0)
                (Text("1").foregroundColor(.white) + Text(":").foregroundColor(WP.lime) + Text("50").foregroundColor(.white))
                    .font(.system(size: 40, weight: .heavy))
                Text("\(oil(5, 50)) ml Öl auf 5 l Benzin").font(.system(size: 12, weight: .semibold)).foregroundColor(WP.mute)
                Spacer(minLength: 0)
            } else {
                // Mittlere Größe: drei schmale Spalten, je Mischung zwei Zeilen (5 l und 10 l) – passt ohne Abschneiden.
                HStack(spacing: 8) {
                    ForEach([25, 33, 50], id: \.self) { ratio in
                        VStack(spacing: 3) {
                            Text("1:\(ratio)").font(.system(size: 18, weight: .heavy)).foregroundColor(WP.lime)
                            HStack(spacing: 4) {
                                Text("\(oil(5, ratio)) ml").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                                Text("· 5 l").font(.system(size: 10)).foregroundColor(WP.mute)
                            }
                            HStack(spacing: 4) {
                                Text("\(oil(10, ratio)) ml").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                                Text("· 10 l").font(.system(size: 10)).foregroundColor(WP.mute)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .widgetURL(URL(string: "rideverse://repair"))
        .widgetBackground()
    }
}

struct MixWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RideVerseMixWidget", provider: StaticProvider()) { _ in MixWidgetView() }
            .configurationDisplayName("2-Takt-Mischung")
            .description("Ölmenge für Zweitakter bei 1:25, 1:33 und 1:50.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
