import SwiftUI
import CoreLocation
import MapKit

enum ZweitaktViewMode: String, CaseIterable { case list, map }

/// Zweitaktkalender-Tab (Partner): Simson-Treffen und Ausfahrten als Terminliste. Spiegel zu Android `ZweitaktScreen.kt`.
/// Vorgabe des Partners: In diesem Bereich und auf dem Weg dorthin gibt es keine bezahlbaren Optionen, keine In-App-Zahlung
/// und keine Plus-Hinweise – alles bleibt kostenlos. Die Farben folgen der gewählten Farbwelt (`AppColor`).
struct ZweitaktView: View {
    @StateObject private var store = ZweitaktStore()
    @State private var mode: ZweitaktViewMode = .list
    /// UID von „Paul.Zweitaktkalender“ (Partner-Account), einmal per Nutzername aufgelöst, damit die
    /// Kopfzeile zu seinem Profil verlinken kann, ohne die UID fest im Code zu hinterlegen.
    @State private var partnerUid: String?

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                if mode == .map {
                    VStack(spacing: RVSpacing.m) {
                        headerCard
                        viewModePicker
                        statusHeader
                        ZweitaktMapView(events: store.visibleEvents, center: store.center)
                    }
                    .padding(.horizontal, RVSpacing.l)
                    .padding(.top, RVSpacing.l)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: RVSpacing.m) {
                            headerCard
                            poweredByRow
                            viewModePicker
                            filterBar
                            statusHeader
                            content
                        }
                        .padding(.horizontal, RVSpacing.l)
                        .padding(.top, RVSpacing.l)
                        .padding(.bottom, RVSpacing.xxl)
                    }
                    .refreshable { await store.refresh(manual: true) }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ZweitaktEvent.self) { ZweitaktDetailView(event: $0) }
        }
        .task { await store.onOpen() }
        .task { await resolvePartnerProfile() }
    }

    /// Löst „Paul.Zweitaktkalender“ einmalig über den Nutzernamen auf (keine feste UID im Code).
    /// Schlägt die Suche fehl oder gibt es das Konto (noch) nicht, bleibt die Kopfzeile einfach nicht antippbar.
    private func resolvePartnerProfile() async {
        guard partnerUid == nil else { return }
        let needle = "paul.zweitaktkalender"
        if let match = try? await AdminRepository().searchUsers(usernamePrefix: needle, limit: 5).first(where: { $0.username.lowercased(with: Locale(identifier: "en_US_POSIX")) == needle }) {
            partnerUid = match.uid
        }
    }

    /// Umschalter zwischen der Terminliste und der Deutschlandkarte mit den Treffen als Pins.
    private var viewModePicker: some View {
        Picker("", selection: $mode) {
            Text(featureText("Liste", "List")).tag(ZweitaktViewMode.list)
            Text(featureText("Karte", "Map")).tag(ZweitaktViewMode.map)
        }
        .pickerStyle(.segmented)
    }

    private var headerCard: some View {
        Group {
            if let partnerUid {
                NavigationLink { UserProfileView(uid: partnerUid) } label: { headerCardContent(linked: true) }
                    .buttonStyle(.plain)
            } else {
                headerCardContent(linked: false)
            }
        }
    }

    /// `linked` zeigt einen dezenten Pfeil, sobald der Partner-Account (Paul.Zweitaktkalender) aufgelöst ist
    /// und die Kopfzeile wirklich zu seinem Profil führt.
    private func headerCardContent(linked: Bool) -> some View {
        HStack(spacing: RVSpacing.l) {
            Image("ZweitaktIcon").resizable().scaledToFit().frame(width: 68, height: 68)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Zweitaktkalender").font(.title2.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                Text("Simson-Treffen in deiner Nähe").font(.subheadline).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            if linked { Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary) }
        }
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(AppColor.pulse, lineWidth: 1.5))
    }

    /// Region (feste 100 km) als Auswahlmenü – „Mein Standort“ oder eines der 16 Bundesländer –, Kalender-Abo und Art-Chips.
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Menu {
                    Button(featureText("Mein Standort", "My location")) { store.useMyLocation() }
                    Button(featureText("Alle (ganz Deutschland)", "All (all of Germany)")) { store.chooseAll() }
                    ForEach(ZweitaktGeo.regions, id: \.self) { region in
                        Button(region) { store.chooseRegion(region) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(regionTitle)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(store.center == nil ? AppColor.onBrand : AppColor.textPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(store.center == nil ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(AppColor.surfaceElevated), in: Capsule())
                }
                // V3: „Kalender abonnieren“ entfällt (Wunsch des Inhabers). Einzelne Termine lassen sich weiter im Termin eintragen und teilen.
                if store.availableTypes.count > 1 {
                    chip(featureText("Alle Arten", "All types"), selected: store.filter == nil) { store.filter = nil }
                    ForEach(store.availableTypes, id: \.self) { type in
                        chip(ZweitaktStore.title(for: type), selected: store.filter == type) { store.filter = type }
                    }
                }
            }
        }
    }

    private var regionTitle: String {
        guard let center = store.center else { return featureText("Region wählen", "Choose region") }
        if center.isAll { return featureText("Alle (ganz Deutschland)", "All (all of Germany)") }
        if let name = center.regionName { return "\(ZweitaktGeo.radiusKm) km · \(name)" }
        return featureText("\(ZweitaktGeo.radiusKm) km um dich", "\(ZweitaktGeo.radiusKm) km around you")
    }

    private var placeName: String {
        if store.center?.isAll == true { return featureText("ganz Deutschland", "all of Germany") }
        return store.center?.regionName ?? featureText("deinen Standort", "your location")
    }

    /// „NÄCHSTE TERMINE · 100 KM“ und darunter der Stand des gespeicherten Abrufs (auch offline sichtbar).
    @ViewBuilder
    private var statusHeader: some View {
        if store.center != nil {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.center?.isAll == true ? featureText("NÄCHSTE TERMINE · GANZ DEUTSCHLAND", "UPCOMING · ALL OF GERMANY")
                                                 : featureText("NÄCHSTE TERMINE · \(ZweitaktGeo.radiusKm) KM", "UPCOMING · \(ZweitaktGeo.radiusKm) KM"))
                    .font(.footnote.weight(.heavy)).tracking(1.2)
                    .foregroundColor(AppColor.accent)
                if let fetchedAt = store.fetchedAt {
                    let note = store.refreshFailed ? featureText(" · Aktualisierung nicht möglich, gespeicherte Termine", " · could not refresh, showing saved events") : ""
                    Text("\(placeName) · \(Self.standText(fetchedAt))\(note)")
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
            }
            .padding(.top, RVSpacing.xs)
        }
    }

    private static func standText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        let today = Calendar.current.isDateInToday(date)
        formatter.dateFormat = today ? "HH:mm" : "dd.MM. HH:mm"
        let time = formatter.string(from: date)
        return today ? featureText("Stand heute, \(time)", "Updated today, \(time)") : featureText("Stand \(time)", "Updated \(time)")
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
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
        if store.center == nil {
            hint(featureText("Wähle deine Region oder erlaube den Standort. Dann zeigen wir dir Termine im Umkreis von \(ZweitaktGeo.radiusKm) km.",
                             "Choose your region or allow your location. We will then show events within \(ZweitaktGeo.radiusKm) km."))
        } else if !store.hasSnapshot && store.isLoading {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxxl)
        } else if !store.hasSnapshot {
            VStack(spacing: RVSpacing.m) {
                Text(featureText("Die Termine konnten nicht geladen werden. Prüfe deine Verbindung.", "The events could not be loaded. Check your connection."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                Button(featureText("Erneut versuchen", "Try again")) { Task { await store.refresh(manual: true) } }.foregroundColor(AppColor.accent)
            }.frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
        } else if store.visibleEvents.isEmpty && store.center?.isAll == true {
            hint(featureText("Aktuell sind keine Termine eingetragen. Schau später wieder vorbei.", "No events are listed right now. Check back later."))
        } else if store.visibleEvents.isEmpty {
            hint(featureText("Keine Termine in \(ZweitaktGeo.radiusKm) km um \(placeName). Wähle eine andere Region oder schau später wieder vorbei.",
                             "No events within \(ZweitaktGeo.radiusKm) km of \(placeName). Choose another region or check back later."))
        } else {
            LazyVStack(spacing: RVSpacing.s) {
                ForEach(store.pagedEvents) { event in
                    NavigationLink(value: event) { row(event) }.buttonStyle(RVPressStyle(scale: 0.98))
                }
                if store.hiddenCount > 0 {
                    Button { store.showMore() } label: {
                        Text(featureText("Weitere Termine anzeigen (\(store.hiddenCount))", "Show more events (\(store.hiddenCount))"))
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
                Text(event.name + (store.distanceKm(event).map { " · ca. \($0) km" } ?? "")).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(2)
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
                // Zweizeilig, damit der Name nie mitten im Wort getrennt wird.
                VStack(alignment: .leading, spacing: 0) {
                    Text("Powered by").foregroundColor(AppColor.textSecondary)
                    HStack(spacing: 4) {
                        Text("Zweitaktkalender").foregroundColor(AppColor.accent).fontWeight(.bold)
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundColor(AppColor.accent)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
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

/// Deutschlandkarte mit allen sichtbaren Terminen als Pins; ohne eigene Koordinaten kann ein
/// Termin nicht einsortiert werden und bleibt nur in der Liste sichtbar.
private struct ZweitaktMapView: View {
    let events: [ZweitaktEvent]
    let center: ZweitaktCenter?
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.1657, longitude: 10.4515),
        span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9))
    @State private var selected: ZweitaktEvent?

    private var pins: [ZweitaktEvent] { events.filter { $0.lat != nil && $0.lng != nil } }

    var body: some View {
        Map(coordinateRegion: $region, annotationItems: pins) { event in
            MapAnnotation(coordinate: CLLocationCoordinate2D(latitude: event.lat!, longitude: event.lng!)) {
                Button { selected = event } label: {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .foregroundColor(AppColor.pulse)
                        .background(Circle().fill(AppColor.onBrand).padding(2))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .onAppear { if !center.isAllOrNil, let first = pins.first, let lat = first.lat, let lng = first.lng {
            region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                                         span: MKCoordinateSpan(latitudeDelta: 4, longitudeDelta: 4))
        } }
        .sheet(item: $selected) { event in NavigationStack { ZweitaktDetailView(event: event) } }
    }
}

private extension Optional where Wrapped == ZweitaktCenter {
    var isAllOrNil: Bool { self == nil || self?.isAll == true }
}

/// Lädt die Termine im festen Umkreis von 100 km um die gewählte Region oder den groben Standort. Zeigt zuerst den gespeicherten
/// Stand (UserDefaults, je Zelle mit Zeitstempel) und lädt nur nach, wenn er abgelaufen ist (3 Stunden) oder per Ziehen zum
/// Aktualisieren (höchstens alle 2 Minuten). Spiegel zu Android `ZweitaktViewModel`.
@MainActor final class ZweitaktStore: ObservableObject {
    @Published private(set) var events: [ZweitaktEvent] = []
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var isLoading = false
    /// Die letzte Aktualisierung ist fehlgeschlagen (ohne gespeicherten Stand: Fehlerzustand, sonst Hinweis „Stand …“).
    @Published private(set) var refreshFailed = false
    @Published private(set) var center: ZweitaktCenter?
    @Published var filter: String? { didSet { resetPaging() } }
    @Published private(set) var limit = ZweitaktStore.pageSize
    private static let pageSize = 15

    private let locator = ZweitaktLocator()
    private var loadingKey: String?
    private var forceLocation = false
    private var locationRequested = false

    private struct CacheEntry: Codable {
        var fetchedAt: Date
        var events: [ZweitaktEvent]
    }
    private static let centerKey = "zweitakt.center.v1"
    private static let entryPrefix = "zweitakt.feed.v2."
    private static let orderKey = "zweitakt.feed.v2.order"
    private static let maxEntries = 6

    init() {
        locator.onLocation = { [weak self] location in Task { @MainActor in self?.apply(location) } }
        UserDefaults.standard.removeObject(forKey: "zweitakt.feed.v1") // alter Speicher ohne Zeitstempel
        center = Self.savedCenter()
        if let center { restore(center) }
    }

    var hasSnapshot: Bool { fetchedAt != nil }

    /// Nächster Termin zuerst; bei gleichem Zeitpunkt der näher gelegene.
    var visibleEvents: [ZweitaktEvent] {
        let list = events.filter { filter == nil || $0.typ == filter }
        return list.sorted { a, b in
            let keyA = a.startDate + (a.startTime ?? "99:99"), keyB = b.startDate + (b.startTime ?? "99:99")
            if keyA != keyB { return keyA < keyB }
            return (distanceKm(a) ?? Int.max) < (distanceKm(b) ?? Int.max)
        }
    }
    var pagedEvents: [ZweitaktEvent] { Array(visibleEvents.prefix(limit)) }
    var hiddenCount: Int { max(0, visibleEvents.count - limit) }
    func showMore() { limit += Self.pageSize }
    private func resetPaging() { limit = Self.pageSize }
    /// Arten-Filter nur, wenn es im Umkreis mehr als eine Art gibt.
    var availableTypes: [String] { ["treffen", "ausfahrt", "cross", "festival"].filter { type in events.contains { $0.typ == type } } }

    static func title(for type: String) -> String {
        switch type {
        case "ausfahrt": return "Ausfahrten"
        case "cross": return "Cross"
        case "festival": return "Festivals"
        default: return "Treffen"
        }
    }

    /// Entfernung von der Zellenmitte (ca.); nur für Termine mit eigenen Koordinaten.
    func distanceKm(_ event: ZweitaktEvent) -> Int? {
        guard let center else { return nil }
        return ZweitaktGeo.distanceKm(event, from: center)
    }

    // MARK: Auswahl

    /// Beim Öffnen des Tabs: gespeicherten Stand zeigen, nur bei Ablauf nachladen. Eine selbst gewählte Region bleibt bestehen;
    /// nur Standort-Nutzer (oder noch keine Auswahl) bekommen – einmal je Start – eine frische, gerundete Zelle.
    func onOpen() async {
        if center?.regionName == nil, center?.isAll != true, !locationRequested { locationRequested = true; locator.start() }
        await refresh(manual: false)
    }

    func useMyLocation() { forceLocation = true; locator.start() }

    func chooseRegion(_ name: String) { setCenter(ZweitaktGeo.regionCenter(name)) }

    /// „Alle (ganz Deutschland)“: kein Umkreis. Ein später eintreffender Standort überschreibt diese Auswahl nicht.
    func chooseAll() { forceLocation = false; setCenter(ZweitaktCenter.all) }

    private func apply(_ location: CLLocation) {
        guard (center?.regionName == nil && center?.isAll != true) || forceLocation else { return }
        forceLocation = false
        setCenter(ZweitaktGeo.center(lat: location.coordinate.latitude, lng: location.coordinate.longitude))
    }

    private func setCenter(_ next: ZweitaktCenter?) {
        guard let next, next != center else { return }
        center = next
        UserDefaults.standard.set(next.isAll ? "all" : "\(next.lat)|\(next.lng)|\(next.regionName ?? "")", forKey: Self.centerKey)
        restore(next)
        refreshFailed = false; filter = nil; resetPaging()
        Task { await refresh(manual: false) }
    }

    // MARK: Laden

    /// Automatisch nur bei abgelaufenem Stand, manuell (Ziehen zum Aktualisieren/„Erneut versuchen“) mit Mindestabstand.
    func refresh(manual: Bool) async {
        guard let target = center, loadingKey != target.key else { return }
        if manual { guard ZweitaktCachePolicy.canRefreshManually(fetchedAt) else { return } }
        else if ZweitaktCachePolicy.isFresh(fetchedAt) { return }
        loadingKey = target.key; isLoading = true
        defer { if loadingKey == target.key { loadingKey = nil; isLoading = false } }
        do {
            let feed = try await ZweitaktFetcher.load(center: target)
            let list = Self.upcoming(feed.events)
            let now = Date()
            save(CacheEntry(fetchedAt: now, events: list), for: target)
            guard center?.key == target.key else { return }
            events = list; fetchedAt = now; refreshFailed = false
            if let filter, !availableTypes.contains(filter) { self.filter = nil }
        } catch {
            if center?.key == target.key { refreshFailed = true }
        }
    }

    // MARK: Speicher

    private static func savedCenter() -> ZweitaktCenter? {
        let saved = UserDefaults.standard.string(forKey: centerKey) ?? ""
        if saved == "all" { return .all }
        let parts = saved.components(separatedBy: "|")
        guard parts.count >= 2, let lat = Double(parts[0]), let lng = Double(parts[1]) else { return nil }
        return ZweitaktGeo.center(lat: lat, lng: lng, regionName: parts.count > 2 && !parts[2].isEmpty ? parts[2] : nil)
    }

    /// Gespeicherten Stand der Zelle anzeigen (sofort, auch ohne Netz); ohne Eintrag bleibt die Liste leer.
    private func restore(_ target: ZweitaktCenter) {
        if let data = UserDefaults.standard.data(forKey: Self.entryPrefix + target.key),
           let entry = try? JSONDecoder().decode(CacheEntry.self, from: data) {
            events = Self.upcoming(entry.events); fetchedAt = entry.fetchedAt
        } else {
            events = []; fetchedAt = nil
        }
    }

    /// Je Zelle ein Eintrag; die letzten sechs bleiben, ältere werden gelöscht.
    private func save(_ entry: CacheEntry, for target: ZweitaktCenter) {
        let defaults = UserDefaults.standard
        let key = Self.entryPrefix + target.key
        guard let data = try? JSONEncoder().encode(entry) else { return }
        defaults.set(data, forKey: key)
        let order = (defaults.stringArray(forKey: Self.orderKey) ?? []).filter { $0 != key } + [key]
        for old in order.dropLast(Self.maxEntries) { defaults.removeObject(forKey: old) }
        defaults.set(Array(order.suffix(Self.maxEntries)), forKey: Self.orderKey)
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
                    // V3: Teilen bringt dem Partner neue Besucher; der Text verlinkt immer auf den Zweitaktkalender.
                    ShareLink(item: event.shareText(pageURL: ZweitaktFetcher.pageURL)) {
                        Label("Termin teilen", systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundColor(AppColor.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(AppColor.accentSoft, in: Capsule())
                    }
                    Link(destination: ZweitaktFetcher.pageURL) {
                        Text("Mehr Termine beim Zweitaktkalender ↗").font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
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
