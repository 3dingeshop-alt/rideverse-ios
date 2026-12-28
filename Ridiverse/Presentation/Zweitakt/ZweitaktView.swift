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
    // Kopfzeile → offizielles Konto des Zweitaktkalenders (Wunsch des Inhabers, 15.12.). Die Nutzer-ID wird beim ersten Tippen
    // über den Nutzernamen gefunden und danach auf dem Gerät gemerkt; ab dann öffnet das Profil ohne Suche.
    @State private var partnerUid: String? = UserDefaults.standard.string(forKey: ZweitaktView.partnerUidKey)
    // Ein einziger Navigationsweg für Termine und Partnerprofil: die Mischung aus `navigationDestination(for:)` und
    // `navigationDestination(isPresented:)` ließ auf iOS einen Zurück-Knopf stehen.
    @State private var path = NavigationPath()
    @State private var partnerLookupFailed = false
    private static let partnerUidKey = "zweitakt.partnerUid.v1"
    private static let partnerUsername = "paul.zweitaktkalender"

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                RVBackdrop()
                if mode == .map {
                    VStack(spacing: RVSpacing.m) {
                        headerCard
                        viewModePicker
                        statusHeader
                        ZweitaktMapView(events: store.mapEvents, center: store.center, radiusKm: store.radiusKm)
                    }
                    .padding(.horizontal, RVSpacing.l)
                    .padding(.top, RVSpacing.l)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: RVSpacing.m) {
                            headerCard
                            poweredByRow
                            ZweitaktReviewCard()
                            ZweitaktMyEventsSection(events: store.currentEvents)
                            viewModePicker
                            RVSearchField(placeholder: featureText("PLZ, Ort oder Treffen suchen", "Search postcode, place or event"), text: $store.searchText)
                            ZweitaktFilterBar(store: store)
                            statusHeader
                            ZweitaktEventList(store: store, placeName: placeName)
                        }
                        .padding(.horizontal, RVSpacing.l)
                        .padding(.top, RVSpacing.l)
                        .padding(.bottom, RVSpacing.xxl)
                    }
                    // Eigene Aufgabe: Zeichnet sich die Ansicht beim Laden neu, bricht iOS sonst den Abruf ab.
                    .refreshable { await Task { await store.refresh(manual: true) }.value }
                }
            }
            // Auf der Startseite des Kalenders gibt es nie eine Leiste und nie einen Zurück-Knopf.
            .navigationBarBackButtonHidden(true)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ZweitaktEvent.self) { ZweitaktDetailView(event: $0).toolbar(.visible, for: .navigationBar) }
            .navigationDestination(for: ZweitaktPartnerRoute.self) { UserProfileView(uid: $0.uid).toolbar(.visible, for: .navigationBar) }
        }
        .task { await store.onOpen() }
    }

    /// Umschalter zwischen der Terminliste und der Deutschlandkarte mit den Treffen als Pins.
    private var viewModePicker: some View {
        Picker("", selection: $mode) {
            Text(featureText("Liste", "List")).tag(ZweitaktViewMode.list)
            Text(featureText("Karte", "Map")).tag(ZweitaktViewMode.map)
        }
        .pickerStyle(.segmented)
    }

    private func openPartner() async {
        if partnerUid == nil {
            let needle = Self.partnerUsername
            if let match = try? await AdminRepository().searchUsers(usernamePrefix: needle, limit: 5)
                .first(where: { $0.username.lowercased(with: Locale(identifier: "en_US_POSIX")) == needle }) {
                partnerUid = match.uid
                UserDefaults.standard.set(match.uid, forKey: Self.partnerUidKey)
            }
        }
        // Doppeltes Antippen während der Suche öffnet das Profil nur einmal.
        if let partnerUid { if path.isEmpty { path.append(ZweitaktPartnerRoute(uid: partnerUid)) } } else { partnerLookupFailed = true }
    }

    private var headerCard: some View {
        Button { Task { await openPartner() } } label: { headerCardContent }
            .buttonStyle(RVPressStyle(scale: 0.98))
            .alert(featureText("Profil nicht gefunden", "Profile not found"), isPresented: $partnerLookupFailed) {
                Button("OK", role: .cancel) {}
            }
    }

    private var headerCardContent: some View {
        HStack(spacing: RVSpacing.l) {
            Image("ZweitaktIcon").resizable().scaledToFit().frame(width: 68, height: 68)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Zweitaktkalender").font(.title2.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                Text(featureText("Simson-Treffen in deiner Nähe", "Simson meets near you")).font(.subheadline).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
        }
        .padding(RVSpacing.l)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
    }

    private var placeName: String {
        if store.center?.isAll == true { return featureText("ganz Deutschland", "all of Germany") }
        return store.center?.regionName ?? featureText("deinen Standort", "your location")
    }

    /// Suche und „Gemerkt“ gelten für alle Termine, nicht nur für den Umkreis – die Überschrift sagt das auch.
    private var statusTitle: String {
        if mode == .list && store.isSearching { return featureText("SUCHE · GANZ DEUTSCHLAND", "SEARCH · ALL OF GERMANY") }
        if store.onlyFavorites { return featureText("GEMERKTE TERMINE", "SAVED EVENTS") }
        if store.center?.isAll == true { return featureText("NÄCHSTE TERMINE · GANZ DEUTSCHLAND", "UPCOMING · ALL OF GERMANY") }
        return featureText("NÄCHSTE TERMINE · \(store.radiusKm) KM", "UPCOMING · \(store.radiusKm) KM")
    }

    /// „NÄCHSTE TERMINE · 100 KM“ und darunter der Stand des gespeicherten Abrufs (auch offline sichtbar).
    @ViewBuilder
    private var statusHeader: some View {
        if store.center != nil {
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.footnote.weight(.heavy)).tracking(1.2)
                    .foregroundColor(AppColor.accent)
                if let fetchedAt = store.fetchedAt {
                    Text("\(placeName) · \(Self.standText(fetchedAt))")
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                if store.refreshFailed || store.sourceUnavailable {
                    ZweitaktOutageNotice(hasSnapshot: store.hasSnapshot, isOffline: store.isOffline)
                        .padding(.top, RVSpacing.xs)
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
                Label(featureText("Event melden", "Report event"), systemImage: "plus")
                    .font(.footnote.weight(.bold)).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, 14).padding(.vertical, 8).background(AppColor.pulse, in: Capsule())
            }
        }
        .padding(.horizontal, RVSpacing.xs)
    }
}

private struct ZweitaktPartnerRoute: Hashable { let uid: String }

/// Deutschlandkarte mit allen sichtbaren Terminen als Pins; ohne eigene Koordinaten kann ein
/// Termin nicht einsortiert werden und bleibt nur in der Liste sichtbar.
private struct ZweitaktMapView: View {
    let events: [ZweitaktEvent]
    let center: ZweitaktCenter?
    let radiusKm: Int
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.1657, longitude: 10.4515),
        span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9))
    @State private var selected: ZweitaktEvent?

    @State private var group: ZweitaktPinCluster?
    @StateObject private var ownLocation = CurrentLocationOnce()
    private var pins: [ZweitaktEvent] { events.filter { $0.lat != nil && $0.lng != nil } }
    /// Termine nahe beieinander erscheinen als Gruppe mit Zahl; beim Hineinzoomen lösen sie sich auf.
    private var clusters: [ZweitaktPinCluster] {
        ZweitaktClustering.clusters(pins, cellSize: ZweitaktClustering.cellSize(latitudeDelta: region.span.latitudeDelta))
    }

    var body: some View {
        Map(coordinateRegion: $region, showsUserLocation: true, annotationItems: clusters) { cluster in
            MapAnnotation(coordinate: CLLocationCoordinate2D(latitude: cluster.lat, longitude: cluster.lng)) {
                if cluster.isGroup {
                    // Kein Button: Der würde Zoomen und Wischen auf der Zahl abfangen. Ein Tipp öffnet, Ziehen/Zoomen geht durch.
                    Text("\(cluster.events.count)")
                        .font(.footnote.weight(.heavy)).foregroundColor(AppColor.onBrand)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(AppColor.pulse))
                        .overlay(Circle().stroke(AppColor.onBrand, lineWidth: 2))
                        .contentShape(Circle())
                        .onTapGesture { open(cluster) }
                        .accessibilityLabel(featureText("\(cluster.events.count) Termine", "\(cluster.events.count) events"))
                        .accessibilityAddTraits(.isButton)
                } else if let event = cluster.events.first {
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .foregroundColor(AppColor.pulse)
                        .background(Circle().fill(AppColor.onBrand).padding(2))
                        .onTapGesture { selected = event }
                        .accessibilityLabel(event.name)
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        // Start: gewählte Region im gewählten Umkreis; herauszoomen zeigt alle Termine in Deutschland.
        .onAppear { if let center, !center.isAll {
            let span = max(Double(radiusKm) * 2.6 / 111, 0.5)
            region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.lat, longitude: center.lng),
                                         span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        } }
        .task { _ = await ownLocation.fetch() } // fragt die Standortfreigabe für den eigenen Punkt an
        .sheet(item: $selected) { event in
            NavigationStack {
                ZweitaktDetailView(event: event)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { selected = nil } } }
            }
        }
        .sheet(item: $group) { cluster in
            NavigationStack {
                List(cluster.events) { event in
                    NavigationLink(destination: ZweitaktDetailView(event: event)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.name).font(.headline)
                            Text(event.rowDateText).font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    /// Gruppe antippen: näher heranzoomen; ist schon fast alles aufgelöst (gleicher Ort), stattdessen die Termine der Gruppe zeigen.
    private func open(_ cluster: ZweitaktPinCluster) {
        guard region.span.latitudeDelta > 0.05 else { group = cluster; return }
        withAnimation {
            region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: cluster.lat, longitude: cluster.lng),
                span: MKCoordinateSpan(latitudeDelta: max(region.span.latitudeDelta / 3, 0.02), longitudeDelta: max(region.span.longitudeDelta / 3, 0.02)))
        }
    }
}

/// Ziel von „Umkreis erweitern“.
enum ZweitaktWidening: Equatable { case radius(Int), all }

/// Lädt die Termine im festen Umkreis von 100 km um die gewählte Region oder den groben Standort. Zeigt zuerst den gespeicherten
/// Stand (UserDefaults, je Zelle mit Zeitstempel) und lädt nur nach, wenn er abgelaufen ist (3 Stunden) oder per Ziehen zum
/// Aktualisieren (höchstens alle 2 Minuten nach einem Fehlversuch). Spiegel zu Android `ZweitaktViewModel`.
@MainActor final class ZweitaktStore: ObservableObject {
    @Published private(set) var events: [ZweitaktEvent] = []
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var isLoading = false
    /// Die letzte Aktualisierung ist fehlgeschlagen (ohne gespeicherten Stand: Fehlerzustand, sonst Hinweis „Stand …“).
    @Published private(set) var refreshFailed = false
    /// Unser Server erreicht den Zweitaktkalender gerade nicht und liefert den letzten Stand.
    @Published private(set) var sourceUnavailable = false
    /// Der letzte Abruf scheiterte, weil das Gerät keine Verbindung hat.
    @Published private(set) var isOffline = false
    /// „Mein Standort“ wurde gewählt, der Standort ist aber gesperrt oder nicht bestimmbar.
    @Published var locationFailed = false
    @Published private(set) var center: ZweitaktCenter?
    @Published var filter: String? { didSet { resetPaging() } }
    @Published var period: ZweitaktPeriod? { didSet { resetPaging() } }
    /// Nur mit Stern gemerkte Termine (lokal auf dem Gerät).
    @Published var onlyFavorites = false { didSet { resetPaging() } }
    /// Suche nach Postleitzahl, Ort oder Name des Treffens; sucht in allen Terminen, unabhängig vom Umkreis.
    @Published var searchText = "" { didSet { resetPaging() } }
    /// Gewählter Umkreis in km (Standard 100); die App lädt alle Termine und filtert selbst.
    @Published var radiusKm: Int = ZweitaktStore.savedRadius() {
        didSet { dropUnavailableFilter(); resetPaging(); UserDefaults.standard.set(radiusKm, forKey: Self.radiusKey) }
    }
    @Published private(set) var limit = ZweitaktStore.pageSize
    private static let pageSize = 15

    private let locator = ZweitaktLocator()
    private var loadingKey: String?
    private var forceLocation = false
    private var locationRequested = false
    private var lastAttempt: Date?

    private struct CacheEntry: Codable {
        var fetchedAt: Date
        var events: [ZweitaktEvent]
    }
    private static let centerKey = "zweitakt.center.v1"
    private static let radiusKey = "zweitakt.radius.v1"
    /// Alle Termine werden unter einem gemeinsamen Schlüssel gespeichert; der Umkreis wird erst beim Anzeigen angewandt.
    private static let feedCenter = ZweitaktCenter.all
    private static func savedRadius() -> Int {
        let saved = UserDefaults.standard.integer(forKey: radiusKey)
        return ZweitaktGeo.radiusOptions.contains(saved) ? saved : ZweitaktGeo.radiusKm
    }
    private static let entryPrefix = "zweitakt.feed.v2."
    private static let orderKey = "zweitakt.feed.v2.order"
    private static let maxEntries = 6

    init() {
        locator.onLocation = { [weak self] location in Task { @MainActor in self?.apply(location) } }
        locator.onUnavailable = { [weak self] in Task { @MainActor in self?.locationUnavailable() } }
        UserDefaults.standard.removeObject(forKey: "zweitakt.feed.v1") // alter Speicher ohne Zeitstempel
        center = Self.savedCenter()
        if center != nil { restore(Self.feedCenter) }
    }

    var hasSnapshot: Bool { fetchedAt != nil }

    /// Kommende und laufende Termine; blieb die App über Nacht offen, fallen vergangene hier heraus.
    var currentEvents: [ZweitaktEvent] { Self.upcoming(events) }

    private var searchWords: [String] { searchText.split(whereSeparator: \.isWhitespace).map(String.init) }
    var isSearching: Bool { !searchWords.isEmpty }
    /// Art oder Zeitraum ist eingeschränkt.
    var hasFilters: Bool { filter != nil || period != nil }
    func resetFilters() { filter = nil; period = nil }

    /// Nächster Termin zuerst; bei gleichem Zeitpunkt der näher gelegene. Suche und „Gemerkt“ gelten unabhängig vom Umkreis.
    var visibleEvents: [ZweitaktEvent] {
        let words = searchWords
        let base = words.isEmpty && !onlyFavorites ? radiusEvents : currentEvents
        return filtered(base, words: words).sorted { a, b in
            let keyA = a.startDate + (a.startTime ?? "99:99"), keyB = b.startDate + (b.startTime ?? "99:99")
            if keyA != keyB { return keyA < keyB }
            return (distanceKm(a) ?? Int.max) < (distanceKm(b) ?? Int.max)
        }
    }

    /// Art, Zeitraum, „Gemerkt“ und Suchwörter anwenden.
    private func filtered(_ list: [ZweitaktEvent], words: [String] = []) -> [ZweitaktEvent] {
        let range = period.flatMap { $0.range(today: ZweitaktFetcher.todayISO()) }
        let saved: Set<String>? = onlyFavorites ? Set(ZweitaktFavorites.shared.ids) : nil
        return list.filter { event in
            if let filter, event.typ != filter { return false }
            if let range, !event.overlaps(range) { return false }
            if let saved, !saved.contains(event.id) { return false }
            return event.matches(words: words)
        }
    }

    /// Termine im gewählten Umkreis (bei „Alle“ und ohne Auswahl alle).
    private var radiusEvents: [ZweitaktEvent] {
        guard let center, !center.isAll else { return currentEvents }
        return ZweitaktGeo.within(currentEvents, of: center, radiusKm: radiusKm)
    }
    /// Karte: alle Termine (Art und Zeitraum gelten, der Umkreis nicht) – herauszoomen zeigt ganz Deutschland.
    var mapEvents: [ZweitaktEvent] { filtered(currentEvents) }

    /// Nächste Stufe, in der es mit den gewählten Filtern wirklich ein Treffen gibt; nil, wenn Erweitern nichts bringt.
    var widening: ZweitaktWidening? {
        guard let center, !center.isAll else { return nil }
        let candidates = filtered(currentEvents)
        guard !candidates.isEmpty else { return nil }
        for km in ZweitaktGeo.radiusOptions where km > radiusKm {
            if !ZweitaktGeo.within(candidates, of: center, radiusKm: km).isEmpty { return .radius(km) }
        }
        return .all
    }

    func widen(to target: ZweitaktWidening) {
        switch target {
        case .radius(let km): radiusKm = km
        case .all: chooseAll()
        }
    }

    /// Gibt es die gewählte Art im neuen Umkreis nicht mehr, gilt wieder „Alle Arten“.
    private func dropUnavailableFilter() {
        guard let filter, !events.isEmpty, !availableTypes.contains(filter) else { return }
        self.filter = nil
    }

    func showMore() { limit += Self.pageSize }
    private func resetPaging() { limit = Self.pageSize }
    /// Arten-Filter nur, wenn es im Umkreis mehr als eine Art gibt.
    var availableTypes: [String] { ["treffen", "ausfahrt", "cross", "festival"].filter { type in radiusEvents.contains { $0.typ == type } } }

    static func title(for type: String) -> String {
        switch type {
        case "ausfahrt": return featureText("Ausfahrten", "Group rides")
        case "cross": return "Cross"
        case "festival": return "Festivals"
        default: return featureText("Treffen", "Meets")
        }
    }

    /// Entfernung von der Zellenmitte (ca.); nur für Termine mit eigenen Koordinaten.
    func distanceKm(_ event: ZweitaktEvent) -> Int? {
        guard let center else { return nil }
        return ZweitaktGeo.distanceKm(event, from: center)
    }

    // MARK: Auswahl

    /// Beim Öffnen des Tabs: gespeicherten Stand sofort zeigen und im Hintergrund nachladen (höchstens alle 2 Minuten). Eine selbst gewählte Region bleibt bestehen;
    /// nur Standort-Nutzer (oder noch keine Auswahl) bekommen – einmal je Start – eine frische, gerundete Zelle.
    func onOpen() async {
        if center?.regionName == nil, center?.isAll != true, !locationRequested { locationRequested = true; locator.start() }
        await refresh(manual: false)
    }

    func useMyLocation() { forceLocation = true; locator.start() }

    /// Eine Region geht vor: Ein noch laufender Standortabruf überschreibt sie nicht.
    func chooseRegion(_ name: String) { forceLocation = false; setCenter(ZweitaktGeo.regionCenter(name)) }

    /// „Alle (ganz Deutschland)“: kein Umkreis. Ein später eintreffender Standort überschreibt diese Auswahl nicht.
    func chooseAll() { forceLocation = false; setCenter(ZweitaktCenter.all) }

    private func apply(_ location: CLLocation) {
        guard (center?.regionName == nil && center?.isAll != true) || forceLocation else { return }
        // Außerhalb von Europa gibt es keine Zelle: nur melden, wenn die Person selbst „Mein Standort“ gewählt hat.
        guard let next = ZweitaktGeo.center(lat: location.coordinate.latitude, lng: location.coordinate.longitude) else {
            locationUnavailable()
            return
        }
        forceLocation = false
        setCenter(next)
    }

    private func locationUnavailable() {
        guard forceLocation else { return }
        forceLocation = false
        locationFailed = true
    }

    private func setCenter(_ next: ZweitaktCenter?) {
        guard let next, next != center else { return }
        center = next
        UserDefaults.standard.set(next.isAll ? "all" : "\(next.lat)|\(next.lng)|\(next.regionName ?? "")", forKey: Self.centerKey)
        // Der Stand gilt für alle Regionen; Fehlerhinweis und Zeitraum bleiben deshalb bestehen.
        if !hasSnapshot { restore(Self.feedCenter) }
        dropUnavailableFilter(); resetPaging()
        Task { await refresh(manual: false) }
    }

    // MARK: Laden

    /// Automatisch und manuell (Ziehen zum Aktualisieren/„Erneut versuchen“) mit demselben Mindestabstand.
    func refresh(manual: Bool) async {
        guard center != nil else { return }
        let target = Self.feedCenter
        guard loadingKey != target.key else { return }
        guard ZweitaktCachePolicy.shouldRefresh(fetchedAt, lastAttempt: lastAttempt) else { return }
        lastAttempt = Date()
        loadingKey = target.key; isLoading = true
        defer { if loadingKey == target.key { loadingKey = nil; isLoading = false } }
        do {
            let feed = try await ZweitaktFetcher.load(center: target)
            let list = Self.upcoming(feed.events)
            // Meldet der Server „veraltet“, bleibt der alte Zeitstempel: die App versucht es beim nächsten Öffnen wieder.
            let stale = feed.stale == true
            let stamp = stale ? (fetchedAt ?? Self.date(feed.fetchedAt) ?? Date()) : Date()
            save(CacheEntry(fetchedAt: stamp, events: list), for: target)
            // Auch wenn inzwischen eine andere Region gewählt wurde: geladen werden immer alle Termine.
            events = list; fetchedAt = stamp; refreshFailed = false; isOffline = false; sourceUnavailable = stale
            ZweitaktReminders.shared.sync(list)
            dropUnavailableFilter()
        } catch {
            // Abgebrochen (z. B. Tab verlassen) ist kein Ausfall; beim nächsten Öffnen wird neu geladen.
            if error is CancellationError || (error as? URLError)?.code == .cancelled { lastAttempt = nil; return }
            isOffline = Self.isConnectionError(error)
            // Ohne Verbindung kam nichts beim Server an: „Erneut versuchen“ darf sofort wirken.
            if isOffline { lastAttempt = nil }
            refreshFailed = true
        }
    }

    private static func isConnectionError(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        let offline: Set<URLError.Code> = [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .dnsLookupFailed]
        return offline.contains(code)
    }

    // MARK: Speicher

    private static func date(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }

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

    @State private var photoStart: PhotoStart?
    private struct PhotoStart: Identifiable { let id: Int }

    var body: some View {
        ZStack {
            RVBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    hero
                    HStack(alignment: .top) {
                        Text(event.name).font(.title2.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                        Spacer(minLength: 0)
                        ZweitaktStarButton(eventId: event.id)
                    }
                    RVGroup {
                        mainInfo
                        RVDivider()
                        info("ticket", event.admissionLabel)
                        if event.camping { RVDivider(); info("tent", featureText("Camping möglich", "Camping available")) }
                        if let crowd = event.crowdTitle {
                            RVDivider()
                            crowdRow(crowd)
                        }
                    }
                    .padding(.horizontal, -RVSpacing.l)
                    actions
                    if !event.weatherDays.isEmpty { ZweitaktWeatherSection(days: event.weatherDays) }
                    if event.photoList.isEmpty {
                        Text(featureText("Für dieses Treffen gibt es noch keine Bilder.", "There are no photos for this event yet."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    } else {
                        photoStrip.fullScreenCover(item: $photoStart) { start in
                            ZweitaktPhotoViewer(urls: event.photoList.map(\.url), index: start.id)
                        }
                    }
                    ZweitaktVideoSection(eventId: event.id)
                    if !event.beschreibung.isEmpty {
                        Text(event.beschreibung).font(.body).foregroundColor(AppColor.textPrimary)
                    }
                    Link(destination: ZweitaktFetcher.pageURL) {
                        Text(featureText("Mehr Termine beim Zweitaktkalender ↗", "More events at Zweitaktkalender ↗")).font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
                    }
                    Text(featureText("Termine von Zweitaktkalender · Angaben ohne Gewähr", "Events by Zweitaktkalender · no guarantee of accuracy")).font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                .padding(RVSpacing.l)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EventFlyerButton(event: event))
    }

    /// Wann, wo, was – fehlende Angaben werden offen benannt statt leer gelassen.
    @ViewBuilder private var mainInfo: some View {
        info("calendar", event.detailDayText, strong: true)
        RVDivider()
        info("clock", event.timeText ?? featureText("Uhrzeit nicht angegeben", "Time not specified"), strong: event.timeText != nil)
        RVDivider()
        info("mappin.and.ellipse", place.isEmpty ? featureText("Ort noch nicht angegeben", "Location not specified yet") : place)
        RVDivider()
        info("tag", event.typeLabel + " · " + event.statusLabel)
    }

    /// Eventseite als Hauptknopf, darunter Kalender, Route und Teilen als große Kacheln.
    private var actions: some View {
        VStack(spacing: RVSpacing.s) {
            if let page = event.eventUrl.flatMap(URL.init(string:)) ?? ZweitaktFetcher.eventPageURL(eventId: event.id) {
                Link(destination: page) {
                    Label(featureText("Eventseite öffnen", "Open event page"), systemImage: "arrow.up.right.square")
                        .font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                }
            }
            HStack(spacing: RVSpacing.s) {
                if let calendar = event.icsUrl.flatMap(URL.init(string:)) ?? ZweitaktFetcher.addToCalendarURL(eventId: event.id) {
                    Link(destination: calendar) { actionTile("calendar.badge.plus", featureText("Kalender", "Calendar")) }
                        .accessibilityLabel(featureText("Zum Kalender hinzufügen", "Add to calendar"))
                }
                if let url = routeURL {
                    Link(destination: url) { actionTile("arrow.triangle.turn.up.right.diamond.fill", featureText("Route", "Route")) }
                        .accessibilityLabel(featureText("Route öffnen", "Open route"))
                }
                // V3: Teilen bringt dem Partner neue Besucher; der Text verlinkt immer auf den Zweitaktkalender.
                ShareLink(item: event.shareText(pageURL: ZweitaktFetcher.pageURL)) {
                    actionTile("square.and.arrow.up", featureText("Teilen", "Share"))
                }
                .accessibilityLabel(featureText("Termin teilen", "Share event"))
            }
        }
    }

    private func actionTile(_ icon: String, _ title: String) -> some View {
        VStack(spacing: RVSpacing.xs) {
            Image(systemName: icon).font(.title3)
            Text(title).font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundColor(AppColor.accent)
        .frame(maxWidth: .infinity, minHeight: 66)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    /// Erstes Foto groß mit Datumskachel; ohne Foto nur die Kachel.
    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            if let photo = event.photoList.first, let url = URL(string: photo.url) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .overlay {
                        CachedAsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            HStack(spacing: RVSpacing.s) {
                ZweitaktDateTile(event: event, width: 66)
                if let soon = ZweitaktCountdown.text(event) { RVBadge(text: soon) }
            }
            .padding(event.photoList.isEmpty ? 0 : RVSpacing.m)
        }
    }

    private var place: String {
        [event.adresse, [event.plz, event.ort].filter { !$0.isEmpty }.joined(separator: " "), event.bundesland].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Andrang: drei Punkte, Beschriftung und – falls vorhanden – der Erfahrungswert des Partners.
    private func crowdRow(_ title: String) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Image(systemName: "person.3").foregroundColor(AppColor.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                HStack(spacing: RVSpacing.xs) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    ForEach(1...3, id: \.self) { level in
                        Circle().fill(level <= event.crowdLevel ? AppColor.accent : AppColor.separator).frame(width: 7, height: 7)
                    }
                }
                if let detail = event.andrangText, !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundColor(AppColor.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
    }

    /// Fotos des Partners: waagerechter Streifen (Bilder werden zwischengespeichert), Tippen öffnet die Eventseite mit allen Bildern.
    private var photoStrip: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("Fotos", "Photos") + ((event.fotosAnzahl ?? 0) > event.photoList.count ? " (\(event.fotosAnzahl ?? 0))" : ""))
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RVSpacing.s) {
                    ForEach(Array(event.photoList.enumerated()), id: \.offset) { offset, photo in
                        if let url = URL(string: photo.vorschauUrl) {
                            CachedAsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                            }
                            .frame(width: 150, height: 112)
                            .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture { photoStart = PhotoStart(id: offset) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel(featureText("Foto groß ansehen", "View photo"))
                        }
                    }
                }
            }
            Text(featureText("Fotos vom Zweitaktkalender, vor Veröffentlichung geprüft.", "Photos from Zweitaktkalender, checked before publishing."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }

    private func info(_ symbol: String, _ text: String, strong: Bool = false) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Image(systemName: symbol).foregroundColor(AppColor.accent).frame(width: 24)
            Text(text).font(strong ? .headline : .subheadline).foregroundColor(AppColor.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
    }

    /// Route in der Karten-App: Koordinaten, sonst Adresse.
    private var routeURL: URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        if let lat = event.lat, let lng = event.lng {
            components?.queryItems = [URLQueryItem(name: "ll", value: "\(lat),\(lng)"), URLQueryItem(name: "q", value: event.ort.isEmpty ? event.name : event.ort)]
        } else if !event.ort.isEmpty || !event.adresse.isEmpty || !event.plz.isEmpty { // nur das Bundesland wäre kein Ziel
            components?.queryItems = [URLQueryItem(name: "q", value: place.replacingOccurrences(of: "\n", with: ", "))]
        } else { return nil }
        return components?.url
    }
}
