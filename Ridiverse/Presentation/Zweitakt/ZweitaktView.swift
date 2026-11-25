import SwiftUI

/// Zweitaktkalender-Tab (Partner): Simson-Treffen und Ausfahrten als Terminliste. Spiegel zu Android `ZweitaktScreen.kt`.
/// Vorgabe des Partners: In diesem Bereich und auf dem Weg dorthin gibt es keine bezahlbaren Optionen, keine In-App-Zahlung
/// und keine Plus-Hinweise – alles bleibt kostenlos. Die Farben folgen der gewählten Farbwelt (`AppColor`).
struct ZweitaktView: View {
    @StateObject private var store = ZweitaktStore()

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        headerCard
                        if store.availableTypes.count > 1 { filterChips }
                        Text("NÄCHSTE TERMINE")
                            .font(.footnote.weight(.heavy)).tracking(1.2)
                            .foregroundColor(AppColor.accent)
                            .padding(.top, RVSpacing.xs)
                        content
                        sourceCard
                    }
                    .padding(.horizontal, RVSpacing.l)
                    .padding(.top, RVSpacing.l)
                    .padding(.bottom, RVSpacing.xxl)
                }
                .refreshable { await store.load() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ZweitaktEvent.self) { ZweitaktDetailView(event: $0) }
        }
        .task { await store.load() }
    }

    private var headerCard: some View {
        HStack(spacing: RVSpacing.l) {
            Text("2T")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundColor(AppColor.onBrand)
                .frame(width: 68, height: 68)
                .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Zweitaktkalender").font(.title2.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                Text("Simson-Treffen in deiner Nähe").font(.subheadline).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(AppColor.pulse, lineWidth: 1.5))
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                chip("Alle", selected: store.filter == nil) { store.filter = nil }
                ForEach(store.availableTypes, id: \.self) { type in
                    chip(ZweitaktStore.title(for: type), selected: store.filter == type) { store.filter = type }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(.semibold))
                .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(selected ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(AppColor.surfaceElevated), in: Capsule())
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
    }

    @ViewBuilder
    private var content: some View {
        if store.isLoading && store.events.isEmpty {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxxl)
        } else if let error = store.error, store.events.isEmpty {
            VStack(spacing: RVSpacing.m) {
                Text(error).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                Button("Erneut versuchen") { Task { await store.load() } }.foregroundColor(AppColor.accent)
            }.frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
        } else if store.visibleEvents.isEmpty {
            Text("Keine Termine gefunden.").font(.subheadline).foregroundColor(AppColor.textSecondary)
                .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
        } else {
            LazyVStack(spacing: RVSpacing.s) {
                ForEach(store.visibleEvents) { event in
                    NavigationLink(value: event) { row(event) }.buttonStyle(RVPressStyle(scale: 0.98))
                }
            }
        }
    }

    private func row(_ event: ZweitaktEvent) -> some View {
        HStack(spacing: RVSpacing.l) {
            VStack(spacing: 0) {
                Text(event.dayNumber).font(.system(size: 28, weight: .heavy, design: .rounded))
                Text(event.monthShort).font(.caption.weight(.heavy)).tracking(1)
            }
            .foregroundColor(AppColor.onBrand)
            .frame(width: 66, height: 66)
            .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(event.ort.isEmpty ? event.name : event.ort.uppercased())
                    .font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                Text(event.name).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5))
        .contentShape(Rectangle())
    }

    /// Quellenangabe mit Link zum Partner.
    private var sourceCard: some View {
        HStack(spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Termine von Zweitaktkalender").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text("zweitaktkalender.pages.dev").font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
            }
            Spacer(minLength: 0)
            Link(destination: ZweitaktFetcher.pageURL) {
                Text("Zur Seite").font(.subheadline.weight(.bold)).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5))
        .padding(.top, RVSpacing.s)
    }
}

/// Lädt die Termine (letzter Stand sofort aus dem Speicher des Geräts, dann frisch) und filtert nach Art.
@MainActor final class ZweitaktStore: ObservableObject {
    @Published private(set) var events: [ZweitaktEvent] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published var filter: String?

    private static let cacheKey = "zweitakt.feed.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey), let feed = try? JSONDecoder().decode(ZweitaktFeed.self, from: data) {
            events = Self.upcoming(feed.events)
        }
    }

    var visibleEvents: [ZweitaktEvent] { filter.map { type in events.filter { $0.typ == type } } ?? events }
    var availableTypes: [String] { ["treffen", "ausfahrt", "cross", "festival"].filter { type in events.contains { $0.typ == type } } }

    static func title(for type: String) -> String {
        switch type {
        case "ausfahrt": return "Ausfahrten"
        case "cross": return "Cross"
        case "festival": return "Festivals"
        default: return "Treffen"
        }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        do {
            let feed = try await ZweitaktFetcher.load()
            events = Self.upcoming(feed.events)
            error = nil
            if let data = try? JSONEncoder().encode(feed) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
            if let filter, !availableTypes.contains(filter) { self.filter = nil }
        } catch {
            if events.isEmpty { self.error = "Die Termine konnten nicht geladen werden. Prüfe deine Verbindung." }
        }
    }

    /// Bereits gespeicherte Termine können inzwischen vorbei sein.
    private static func upcoming(_ list: [ZweitaktEvent]) -> [ZweitaktEvent] {
        let today = ZweitaktFetcher.todayISO()
        return list.filter { ($0.endDate ?? $0.startDate) >= today }
    }
}

/// Einzeltermin: Datum, Ort, Art, Eintritt, Beschreibung und Route. Nur Anzeige – keine Zahlung, keine Anmeldung.
struct ZweitaktDetailView: View {
    let event: ZweitaktEvent

    var body: some View {
        ZStack {
            RVBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    Text(event.name).font(.title2.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                    RVGroup {
                        info("calendar", event.dateText + (event.startTime.map { " · \($0) Uhr" } ?? ""))
                        RVDivider()
                        info("mappin.and.ellipse", place)
                        RVDivider()
                        info("tag", event.typeTitle + " · " + event.statusTitle)
                        RVDivider()
                        info("ticket", event.admissionTitle)
                        if event.camping { RVDivider(); info("tent", "Camping möglich") }
                    }
                    .padding(.horizontal, -RVSpacing.l)
                    if !event.beschreibung.isEmpty {
                        Text(event.beschreibung).font(.body).foregroundColor(AppColor.textPrimary)
                    }
                    if let url = routeURL {
                        Link(destination: url) {
                            Label("Route öffnen", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.headline).foregroundColor(AppColor.onBrand)
                                .frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(AppColor.pulse, in: Capsule())
                        }
                    }
                    Text("Termine von Zweitaktkalender · Angaben ohne Gewähr").font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                .padding(RVSpacing.l)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var place: String {
        [event.adresse, [event.plz, event.ort].filter { !$0.isEmpty }.joined(separator: " "), event.bundesland].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func info(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Image(systemName: symbol).foregroundColor(AppColor.accent).frame(width: 24)
            Text(text).font(.subheadline).foregroundColor(AppColor.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
    }

    /// Route in der Karten-App: Koordinaten, sonst Adresse.
    private var routeURL: URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        if let lat = event.lat, let lng = event.lng {
            components?.queryItems = [URLQueryItem(name: "ll", value: "\(lat),\(lng)"), URLQueryItem(name: "q", value: event.ort.isEmpty ? event.name : event.ort)]
        } else if !place.isEmpty {
            components?.queryItems = [URLQueryItem(name: "q", value: place.replacingOccurrences(of: "\n", with: ", "))]
        } else { return nil }
        return components?.url
    }
}
