import Foundation

/// Termine des Zweitaktkalenders (Partner). Gemeinsam für App und Widget; Spiegel zu Android `ZweitaktEvent.kt`.
/// Daten kommen bevorzugt von unserem Zwischenspeicher (`zweitaktEvents`), nur ersatzweise direkt vom Partner.
/// Ein vom Partner geprüftes Foto zu einem Treffen (nur Adressen auf zweitaktkalender.com).
struct ZweitaktPhoto: Codable, Hashable {
    let vorschauUrl: String
    let url: String
    var breite: Int? = nil
    var hoehe: Int? = nil
}

struct ZweitaktEvent: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let startDate: String          // JJJJ-MM-TT
    var endDate: String?
    var startTime: String?         // HH:MM
    var ort: String
    var adresse: String
    var plz: String
    var bundesland: String
    var lat: Double?
    var lng: Double?
    var typ: String                // treffen | ausfahrt | cross | festival
    var eintritt: String           // kostenlos | kostenpflichtig | unbekannt
    var preis: String?
    var camping: Bool
    var status: String             // bestaetigt | erwartet
    var beschreibung: String
    // Neu (Partner, 15.12.2026): alle optional, damit ältere Serverstände und gespeicherte Antworten weiter lesbar bleiben.
    var andrang: String? = nil         // wenig | mittel | viel; leer = unbekannt
    var andrangLabel: String? = nil
    var andrangText: String? = nil
    var fotos: [ZweitaktPhoto]? = nil
    var fotosAnzahl: Int? = nil
    var eventUrl: String? = nil
    var icsUrl: String? = nil

    private static let months = ["JAN", "FEB", "MÄR", "APR", "MAI", "JUN", "JUL", "AUG", "SEP", "OKT", "NOV", "DEZ"]

    /// Tag und Monat aus dem Datum – ohne Zeitzonen-Rechnung, damit der Kalendertag immer stimmt.
    var dayNumber: String { String(Int(startDate.suffix(2)) ?? 0) }
    var monthShort: String {
        let index = (Int(startDate.dropFirst(5).prefix(2)) ?? 1) - 1
        return Self.months.indices.contains(index) ? Self.months[index] : ""
    }

    /// Anzeige-Datum „13.12.2026“ bzw. „13.12.2026 – 14.12.2026“.
    var dateText: String {
        let start = Self.german(startDate)
        guard let endDate, endDate != startDate else { return start }
        return start + " – " + Self.german(endDate)
    }
    private static func german(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        return parts.count == 3 ? "\(parts[2]).\(parts[1]).\(parts[0])" : iso
    }

    var typeTitle: String {
        switch typ {
        case "ausfahrt": return "Ausfahrt"
        case "cross": return "Cross"
        case "festival": return "Festival"
        default: return "Treffen"
        }
    }
    var admissionTitle: String {
        switch eintritt {
        case "kostenlos": return "Eintritt kostenlos"
        case "kostenpflichtig": return preis.map { "Eintritt: \($0)" } ?? "Eintritt kostenpflichtig"
        default: return "Eintritt unbekannt"
        }
    }
    var statusTitle: String { status == "bestaetigt" ? "Bestätigt" : "Erwartet" }

    /// Anzeige für den Andrang: Beschriftung des Partners, sonst eine eigene; nil, solange der Partner nichts angibt.
    var crowdTitle: String? {
        guard let andrang, ["wenig", "mittel", "viel"].contains(andrang) else { return nil }
        if let label = andrangLabel, !label.isEmpty { return label }
        return andrang == "viel" ? "Gut besucht" : (andrang == "mittel" ? "Mäßig besucht" : "Eher ruhig")
    }
    /// 1…3 gefüllte Punkte für wenig/mittel/viel.
    var crowdLevel: Int { ["wenig": 1, "mittel": 2, "viel": 3][andrang ?? ""] ?? 0 }
    var photoList: [ZweitaktPhoto] { fotos ?? [] }

    /// V3: Text zum Teilen eines Termins; verlinkt immer auf den Zweitaktkalender (Spiegel zu Android `shareText`).
    func shareText(pageURL: URL) -> String {
        [name,
         dateText + (startTime.map { " · \($0) Uhr" } ?? ""),
         [ort, bundesland].filter { !$0.isEmpty }.joined(separator: ", "),
         "Termine vom Zweitaktkalender: \(pageURL.absoluteString)"]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// Grobe Region-Zelle für den Zweitaktkalender: ein auf 0,1 Grad (ca. 7 x 11 km) gerundeter Mittelpunkt. Es gibt nie genauere
/// Koordinaten – weder im Gerätespeicher noch in Abfragen. Spiegel zu Android `ZweitaktGeo.kt` und `functions/zweitakt-geo.js`.
/// `regionName` ist gesetzt, wenn die Person ein Bundesland gewählt hat, sonst stammt die Zelle vom Standort des Geräts.
/// `isAll` ist die Auswahl „Alle (ganz Deutschland)“: kein Umkreis, alle kommenden Termine (Cache-Zelle `all`, Abruf mit `?all=1`).
struct ZweitaktCenter: Equatable {
    let lat: Double
    let lng: Double
    var regionName: String?
    var isAll = false
    var key: String { isAll ? "all" : String(format: "%.1f,%.1f", lat, lng) }

    /// Auswahl „Alle“; die Koordinaten sind ohne Bedeutung und werden nie gesendet.
    static let all = ZweitaktCenter(lat: 0, lng: 0, regionName: nil, isAll: true)
}

/// Umkreis um die Zelle: Standard 100 km, wählbar aus `radiusOptions`.
enum ZweitaktGeo {
    static let radiusKm = 100
    static let radiusOptions = [25, 50, 100, 200, 300]
    /// Mittelpunkte der 16 Bundesländer (Landeshauptstädte, bereits auf dem 0,1-Grad-Raster).
    static let regionCenters: [(name: String, lat: Double, lng: Double)] = [
        ("Baden-Württemberg", 48.8, 9.2), ("Bayern", 48.1, 11.6), ("Berlin", 52.5, 13.4), ("Brandenburg", 52.4, 13.1),
        ("Bremen", 53.1, 8.8), ("Hamburg", 53.6, 10.0), ("Hessen", 50.1, 8.2), ("Mecklenburg-Vorpommern", 53.6, 11.4),
        ("Niedersachsen", 52.4, 9.7), ("Nordrhein-Westfalen", 51.2, 6.8), ("Rheinland-Pfalz", 50.0, 8.3), ("Saarland", 49.2, 7.0),
        ("Sachsen", 51.1, 13.7), ("Sachsen-Anhalt", 52.1, 11.6), ("Schleswig-Holstein", 54.3, 10.1), ("Thüringen", 51.0, 11.0),
    ]
    static var regions: [String] { regionCenters.map { $0.name } }

    private static func snap(_ value: Double) -> Double { floor(value * 10 + 0.5) / 10 }

    /// Koordinaten -> gerundete Zelle; ungültig oder außerhalb von Europa -> nil.
    static func center(lat: Double, lng: Double, regionName: String? = nil) -> ZweitaktCenter? {
        guard lat.isFinite, lng.isFinite, (34.0...72.0).contains(lat), (-25.0...45.0).contains(lng) else { return nil }
        return ZweitaktCenter(lat: snap(lat), lng: snap(lng), regionName: regionName)
    }

    static func regionCenter(_ name: String) -> ZweitaktCenter? {
        guard let item = regionCenters.first(where: { $0.name == name }) else { return nil }
        return center(lat: item.lat, lng: item.lng, regionName: name)
    }

    /// Entfernung in km (Haversine).
    static func distanceKm(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad
        let dLng = (lng2 - lng1) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * 6371 * asin(min(1, h.squareRoot()))
    }

    /// Entfernung eines Termins mit eigenen Koordinaten zur Zelle in ganzen km; ohne Koordinaten nil.
    static func distanceKm(_ event: ZweitaktEvent, from center: ZweitaktCenter) -> Int? {
        guard !center.isAll else { return nil }
        guard let lat = event.lat, let lng = event.lng else { return nil }
        return Int(distanceKm(center.lat, center.lng, lat, lng).rounded())
    }

    /// Termine im Umkreis von 100 km. Ohne eigene Koordinaten gilt der Mittelpunkt des Bundeslandes; ohne bekanntes Bundesland entfällt der Termin.
    static func within(_ list: [ZweitaktEvent], of center: ZweitaktCenter, radiusKm: Int = ZweitaktGeo.radiusKm) -> [ZweitaktEvent] {
        if center.isAll { return list }
        return list.filter { event in
            var point: (Double, Double)?
            if let lat = event.lat, let lng = event.lng { point = (lat, lng) }
            else if let region = regionCenters.first(where: { $0.name == event.bundesland }) { point = (region.lat, region.lng) }
            guard let point else { return false }
            return distanceKm(center.lat, center.lng, point.0, point.1) <= Double(radiusKm)
        }
    }
}

/// Gültigkeit des lokalen Zwischenspeichers (3 Stunden, wie auf dem Server) und Mindestabstand für manuelles Aktualisieren (2 Minuten).
enum ZweitaktCachePolicy {
    static let ttl: TimeInterval = 3 * 3600
    static let minManualRefresh: TimeInterval = 120
    static func isFresh(_ fetchedAt: Date?, now: Date = Date()) -> Bool {
        guard let fetchedAt else { return false }
        let age = now.timeIntervalSince(fetchedAt)
        return age >= 0 && age < ttl
    }
    static func canRefreshManually(_ fetchedAt: Date?, now: Date = Date()) -> Bool {
        guard let fetchedAt else { return true }
        let age = now.timeIntervalSince(fetchedAt)
        return age < 0 || age >= minManualRefresh
    }
}

struct ZweitaktFeed: Codable {
    var events: [ZweitaktEvent]
    var stand: String
}

enum ZweitaktFetcher {
    /// Unser Zwischenspeicher (Cloud Function, Region europe-west3) – die App fragt nicht den Partner.
    static let endpoint = URL(string: "https://europe-west3-scootverse-d7c90.cloudfunctions.net/zweitaktEvents")!
    /// Quelle des Partners; nur Ersatz, solange unser Zwischenspeicher nicht erreichbar ist.
    static let partnerEndpoint = URL(string: "https://zweitaktkalender.com/api/events")!
    static let pageURL = URL(string: "https://zweitaktkalender.com")!
    /// Kalender-Abo (iCalendar) aus unserer Cloud Function: https für einzelne Termine, webcal für das Abo.
    static let calendarEndpoint = "https://europe-west3-scootverse-d7c90.cloudfunctions.net/zweitaktCalendar"

    /// Abo-Adresse (webcal://): 100 km um die gerundete Zelle, optional nach Art gefiltert – der Kalender aktualisiert sich selbst.
    static func subscribeURL(center: ZweitaktCenter?, type: String?) -> URL? {
        guard let center else { return nil }
        var components = URLComponents(string: calendarEndpoint)
        var items = locationItems(center)
        if let type { items.append(URLQueryItem(name: "typ", value: type)) }
        components?.queryItems = items
        components?.scheme = "webcal"
        return components?.url
    }

    /// „Alle“ sendet immer `all=1` (nie ohne Parameter, damit es nicht mit dem Altverhalten verwechselt wird; Vertrag §3).
    private static func locationItems(_ center: ZweitaktCenter) -> [URLQueryItem] {
        if center.isAll { return [URLQueryItem(name: "all", value: "1")] }
        return [URLQueryItem(name: "lat", value: String(format: "%.1f", center.lat)), URLQueryItem(name: "lng", value: String(format: "%.1f", center.lng))]
    }

    /// Abruf-Adresse: mit Zelle nur die Termine im Umkreis (gemeinsamer Zwischenspeicher je Zelle), ohne Zelle alle.
    static func eventsURL(center: ZweitaktCenter?) -> URL {
        guard let center, var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return endpoint }
        components.queryItems = locationItems(center)
        return components.url ?? endpoint
    }

    /// Einzelner Termin als Kalenderdatei des Partners (https, öffnet die Kalender-Vorschau). Sie enthält alle Angaben (Ort, Uhrzeit,
    /// Eintritt) und wird beim Partner aktuell gehalten: Verschiebungen und Absagen ziehen im eingetragenen Termin mit.
    static func addToCalendarURL(eventId: String) -> URL? {
        guard let name = eventId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), !name.isEmpty else { return nil }
        return URL(string: "https://zweitaktkalender.com/events/\(name).ics")
    }

    /// Eigene Seite des Termins beim Partner (Fotos, Andrang, alle Angaben).
    static func eventPageURL(eventId: String) -> URL? {
        guard let name = eventId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), !name.isEmpty else { return nil }
        return URL(string: "https://zweitaktkalender.com/treffen/\(name)")
    }

    /// Formular des Partners zum Melden neuer Termine.
    static let reportURL = URL(string: "https://zweitaktkalender.com/melden")!

    /// Termine laden; mit Zelle nur der Umkreis von 100 km (die App prüft ihn zusätzlich selbst – ältere Serverstände liefern alle Termine).
    static func load(center: ZweitaktCenter? = nil) async throws -> ZweitaktFeed {
        var feed: ZweitaktFeed
        do {
            let data = try await fetch(eventsURL(center: center))
            feed = try JSONDecoder().decode(ZweitaktFeed.self, from: data)
        } catch {
            feed = try await loadFromPartner()
        }
        if let center { feed.events = ZweitaktGeo.within(feed.events, of: center) }
        return feed
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count < 2_000_000 else { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: Ersatzweg (Format des Partners)

    private struct PartnerEvent: Decodable {
        let id: String?, name: String?, start_date: String?, end_date: String?, start_time: String?
        let ort: String?, adresse: String?, plz: String?, bundesland: String?
        let lat: Double?, lng: Double?
        let typ: String?, eintritt: String?, status: String?, beschreibung: String?
        let camping: Int?
        let preis: PartnerPrice?
        let andrang: String?, andrang_label: String?, andrang_text: String?
        let fotos: [PartnerPhoto]?
        let fotos_anzahl: Int?
        let url: String?, ics_url: String?
    }
    private struct PartnerPhoto: Decodable { let vorschau_url: String?, url: String?, breite: Int?, hoehe: Int? }
    /// Nur https-Adressen auf zweitaktkalender.com werden angezeigt bzw. geladen.
    static func trusted(_ value: String?) -> String? {
        guard let value, let url = URL(string: value), url.scheme == "https", let host = url.host?.lowercased(),
              host == "zweitaktkalender.com" || host.hasSuffix(".zweitaktkalender.com") else { return nil }
        return value
    }
    /// Preis kann Zahl oder Text sein.
    private struct PartnerPrice: Decodable {
        let text: String
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(String.self) { text = value }
            else if let value = try? container.decode(Double.self) { text = String(format: "%g €", value) }
            else { text = "" }
        }
    }
    private struct PartnerFeed: Decodable {
        let events: [PartnerEvent]?
        let stand: String?
    }
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    private struct LossyFeed: Decodable {
        let events: [Lossy<PartnerEvent>]?
        let stand: String?
    }

    private static func loadFromPartner() async throws -> ZweitaktFeed {
        let data = try await fetch(partnerEndpoint)
        let raw = try JSONDecoder().decode(LossyFeed.self, from: data)
        let today = todayISO()
        let events = (raw.events ?? []).compactMap { $0.value }.compactMap { item -> ZweitaktEvent? in
            guard let id = item.id, let name = item.name, let start = item.start_date, start.count == 10 else { return nil }
            let end = item.end_date.flatMap { $0.count == 10 && $0 >= start ? $0 : nil }
            guard (end ?? start) >= today else { return nil }
            return ZweitaktEvent(
                id: id, name: name, startDate: start, endDate: end, startTime: item.start_time,
                ort: item.ort ?? "", adresse: item.adresse ?? "", plz: item.plz ?? "", bundesland: item.bundesland ?? "",
                lat: item.lat, lng: item.lng,
                typ: ["treffen", "ausfahrt", "cross", "festival"].contains(item.typ ?? "") ? item.typ! : "treffen",
                eintritt: ["kostenlos", "kostenpflichtig", "unbekannt"].contains(item.eintritt ?? "") ? item.eintritt! : "unbekannt",
                preis: item.preis?.text.isEmpty == false ? item.preis?.text : nil,
                camping: (item.camping ?? 0) == 1,
                status: item.status == "bestaetigt" ? "bestaetigt" : "erwartet",
                beschreibung: item.beschreibung ?? "",
                andrang: ["wenig", "mittel", "viel"].contains(item.andrang ?? "") ? item.andrang : nil,
                andrangLabel: item.andrang_label, andrangText: item.andrang_text,
                fotos: (item.fotos ?? []).compactMap { photo in
                    guard let url = trusted(photo.url) else { return nil }
                    return ZweitaktPhoto(vorschauUrl: trusted(photo.vorschau_url) ?? url, url: url, breite: photo.breite, hoehe: photo.hoehe)
                }.prefix(6).map { $0 },
                fotosAnzahl: item.fotos_anzahl,
                eventUrl: trusted(item.url), icsUrl: trusted(item.ics_url)
            )
        }
        .sorted { ($0.startDate + ($0.startTime ?? "99:99")) < ($1.startDate + ($1.startTime ?? "99:99")) }
        return ZweitaktFeed(events: Array(events.prefix(300)), stand: raw.stand ?? "")
    }

    /// Heutiges Datum in Deutschland als JJJJ-MM-TT.
    static func todayISO() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Berlin")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
