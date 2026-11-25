import SwiftUI
import CoreLocation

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
                        poweredByRow
                        filterBar
                        Text("NÄCHSTE TERMINE")
                            .font(.footnote.weight(.heavy)).tracking(1.2)
                            .foregroundColor(AppColor.accent)
                            .padding(.top, RVSpacing.xs)
                        content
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
        .task { await store.load(); store.requestLocation() }
    }

    private var headerCard: some View {
        HStack(spacing: RVSpacing.l) {
            Image("ZweitaktIcon").resizable().scaledToFit().frame(width: 68, height: 68)
                .accessibilityHidden(true)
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

    /// Region (Bundesland) als Auswahlmenü, Art als Chips – dazu zeigt die Liste zunächst nur die nächsten Termine.
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                if !store.events.isEmpty {
                    Menu {
                        Button("Alle Regionen") { store.chooseRegion(nil) }
                        ForEach(ZweitaktStore.allRegions, id: \.self) { region in
                            Button("\(region) (\(store.count(in: region)))") { store.chooseRegion(region) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(store.region ?? "Alle Regionen")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(store.region == nil ? AppColor.textPrimary : AppColor.onBrand)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(store.region == nil ? AnyShapeStyle(AppColor.surfaceElevated) : AnyShapeStyle(AppColor.pulse), in: Capsule())
                    }
                }
                // Kalender abonnieren: der Feed passt sich der gewählten Region und Art an und aktualisiert sich selbst.
                if let subscribe = ZweitaktFetcher.subscribeURL(region: store.region, type: store.filter) {
                    Link(destination: subscribe) {
                        Label("Kalender abonnieren", systemImage: "calendar.badge.plus")
                            .font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(AppColor.accentSoft, in: Capsule())
                    }
                }
                if store.availableTypes.count > 1 {
                    chip("Alle Arten", selected: store.filter == nil) { store.filter = nil }
                    ForEach(store.availableTypes, id: \.self) { type in
                        chip(ZweitaktStore.title(for: type), selected: store.filter == type) { store.filter = type }
                    }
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
                ForEach(store.pagedEvents) { event in
                    NavigationLink(value: event) { row(event) }.buttonStyle(RVPressStyle(scale: 0.98))
                }
                if store.hiddenCount > 0 {
                    Button { store.showMore() } label: {
                        Text("Weitere Termine anzeigen (\(store.hiddenCount))")
                            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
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
                Text(event.name + (store.distanceText(event).map { " · " + $0 } ?? "")).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5))
        .contentShape(Rectangle())
    }

    /// Quellenangabe („Powered by“) und „Event melden“ direkt unter dem Kopf, damit beides ohne Scrollen antippbar ist.
    private var poweredByRow: some View {
        HStack(spacing: RVSpacing.m) {
            Link(destination: ZweitaktFetcher.pageURL) {
                HStack(spacing: 4) {
                    Text("Powered by").foregroundColor(AppColor.textSecondary)
                    Text("Zweitaktkalender").foregroundColor(AppColor.accent).fontWeight(.bold)
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundColor(AppColor.accent)
                }
                .font(.footnote)
            }
            Spacer(minLength: 0)
            Link(destination: ZweitaktFetcher.reportURL) {
                Label("Event melden", systemImage: "plus")
                    .font(.footnote.weight(.bold)).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(.horizontal, RVSpacing.xs)
    }
}

/// Lädt die Termine (letzter Stand sofort aus dem Speicher des Geräts, dann frisch) und filtert nach Art.
@MainActor final class ZweitaktStore: ObservableObject {
    @Published private(set) var events: [ZweitaktEvent] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published var filter: String? { didSet { resetPaging() } }
    @Published var region: String? { didSet { resetPaging() } }
    @Published private(set) var location: CLLocation?
    /// Alle 16 Bundesländer (Schreibweise wie beim Partner).
    static let allRegions = ["Baden-Württemberg", "Bayern", "Berlin", "Brandenburg", "Bremen", "Hamburg", "Hessen", "Mecklenburg-Vorpommern",
                             "Niedersachsen", "Nordrhein-Westfalen", "Rheinland-Pfalz", "Saarland", "Sachsen", "Sachsen-Anhalt", "Schleswig-Holstein", "Thüringen"]
    private let locator = ZweitaktLocator()
    /// Hat die Person die Region selbst gewählt, wird sie nicht mehr automatisch gesetzt.
    private var userChoseRegion = false
    private var resolvingRegion = false
    @Published private(set) var limit = ZweitaktStore.pageSize
    private static let pageSize = 15

    private static let cacheKey = "zweitakt.feed.v1"

    init() {
        locator.onLocation = { [weak self] location in Task { @MainActor in self?.apply(location) } }
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey), let feed = try? JSONDecoder().decode(ZweitaktFeed.self, from: data) {
            events = Self.upcoming(feed.events)
        }
    }

    var visibleEvents: [ZweitaktEvent] {
        events.filter { (filter == nil || $0.typ == filter) && (region == nil || $0.bundesland == region) }
    }
    var pagedEvents: [ZweitaktEvent] { Array(visibleEvents.prefix(limit)) }
    var hiddenCount: Int { max(0, visibleEvents.count - limit) }
    func count(in region: String) -> Int { events.filter { $0.bundesland == region }.count }
    func chooseRegion(_ value: String?) { userChoseRegion = true; region = value }

    func requestLocation() { locator.start() }

    /// Standort erhalten: das Bundesland, in dem die Person wirklich ist, per Ortsauflösung bestimmen und vorwählen (nur einmal
    /// und nur, wenn noch nichts gewählt wurde). Früher wurde die Region des nächsten Termins genommen – das lag falsch,
    /// sobald es im eigenen Bundesland keinen Termin gibt. Lässt sich das Bundesland nicht bestimmen, bleibt „Alle Regionen“.
    private func apply(_ newLocation: CLLocation) {
        location = newLocation
        guard !userChoseRegion, region == nil, !resolvingRegion else { return }
        resolvingRegion = true
        CLGeocoder().reverseGeocodeLocation(newLocation, preferredLocale: Locale(identifier: "de_DE")) { [weak self] placemarks, _ in
            let area = placemarks?.first?.administrativeArea ?? ""
            Task { @MainActor in
                guard let self else { return }
                self.resolvingRegion = false
                if !self.userChoseRegion, self.region == nil, let match = Self.matchRegion(area) { self.region = match }
            }
        }
    }

    /// Ordnet den Namen der Ortsauflösung einem der 16 Bundesländer zu (ohne Groß-/Kleinschreibung und Umlaute; „Sachsen“ ≠ „Sachsen-Anhalt“).
    static func matchRegion(_ area: String) -> String? {
        func fold(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE")) }
        let key = fold(area)
        guard !key.isEmpty else { return nil }
        if let exact = allRegions.first(where: { fold($0) == key }) { return exact }
        return allRegions.filter { key.contains(fold($0)) }.max { $0.count < $1.count }
    }

    private func distance(_ event: ZweitaktEvent, from location: CLLocation) -> CLLocationDistance {
        guard let lat = event.lat, let lng = event.lng else { return .greatestFiniteMagnitude }
        return CLLocation(latitude: lat, longitude: lng).distance(from: location)
    }

    func distanceText(_ event: ZweitaktEvent) -> String? {
        guard let location, event.lat != nil, event.lng != nil else { return nil }
        return "\(Int((distance(event, from: location) / 1000).rounded())) km"
    }
    func showMore() { limit += Self.pageSize }
    private func resetPaging() { limit = Self.pageSize }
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
            // Standort kam eventuell vor den Terminen an: Region jetzt vorwählen.
            if let location, !userChoseRegion, region == nil { apply(location) }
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
                    if let calendar = ZweitaktFetcher.addToCalendarURL(eventId: event.id) {
                        Link(destination: calendar) {
                            Label("Zum Kalender hinzufügen", systemImage: "calendar.badge.plus")
                                .font(.headline).foregroundColor(AppColor.accent)
                                .frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(AppColor.accentSoft, in: Capsule())
                        }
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
