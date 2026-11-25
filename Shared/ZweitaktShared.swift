import Foundation

/// Termine des Zweitaktkalenders (Partner). Gemeinsam für App und Widget; Spiegel zu Android `ZweitaktEvent.kt`.
/// Daten kommen bevorzugt von unserem Zwischenspeicher (`zweitaktEvents`), nur ersatzweise direkt vom Partner.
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
}

struct ZweitaktFeed: Codable {
    var events: [ZweitaktEvent]
    var stand: String
}

enum ZweitaktFetcher {
    /// Unser Zwischenspeicher (Cloud Function, Region europe-west3) – die App fragt nicht den Partner.
    static let endpoint = URL(string: "https://europe-west3-scootverse-d7c90.cloudfunctions.net/zweitaktEvents")!
    /// Quelle des Partners; nur Ersatz, solange unser Zwischenspeicher nicht erreichbar ist.
    static let partnerEndpoint = URL(string: "https://zweitaktkalender.pages.dev/api/events")!
    static let pageURL = URL(string: "https://zweitaktkalender.pages.dev")!
    /// Kalender-Abo (iCalendar) aus unserer Cloud Function: https für einzelne Termine, webcal für das Abo.
    static let calendarEndpoint = "https://europe-west3-scootverse-d7c90.cloudfunctions.net/zweitaktCalendar"

    /// Abo-Adresse (webcal://), optional nach Bundesland und Art gefiltert – der Kalender aktualisiert sich selbst.
    static func subscribeURL(region: String?, type: String?) -> URL? {
        var components = URLComponents(string: calendarEndpoint)
        var items: [URLQueryItem] = []
        if let region { items.append(URLQueryItem(name: "region", value: region)) }
        if let type { items.append(URLQueryItem(name: "typ", value: type)) }
        components?.queryItems = items.isEmpty ? nil : items
        components?.scheme = "webcal"
        return components?.url
    }

    /// Einzelner Termin als Datei zum Hinzufügen zum Kalender (https, öffnet im Browser die Kalender-Vorschau).
    static func addToCalendarURL(eventId: String) -> URL? {
        var components = URLComponents(string: calendarEndpoint)
        components?.queryItems = [URLQueryItem(name: "id", value: eventId)]
        return components?.url
    }

    /// Formular des Partners zum Melden neuer Termine.
    static let reportURL = URL(string: "https://zweitaktkalender.pages.dev/melden")!

    static func load() async throws -> ZweitaktFeed {
        do {
            let data = try await fetch(endpoint)
            let feed = try JSONDecoder().decode(ZweitaktFeed.self, from: data)
            return feed
        } catch {
            return try await loadFromPartner()
        }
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
                beschreibung: item.beschreibung ?? ""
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
