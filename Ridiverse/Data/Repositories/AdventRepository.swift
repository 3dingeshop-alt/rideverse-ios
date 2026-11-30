import Foundation
import FirebaseFunctions

/// Ein Preis hinter einer Tür (Advents-Sonntage, Heiligabend): Titel und Foto, vom Admin gepflegt.
struct AdventPrize: Identifiable, Equatable {
    let key: String
    let door: Int
    let title: String
    let imageUrl: String?
    /// Optional: Partner/Sponsor mit Link und Logo (vom Admin gepflegt).
    var sponsorName = ""
    var linkUrl: String?
    var logoUrl: String?
    var needsAddress = true
    var autoReply = false
    var id: String { key }
}

/// Ein Gewinn dieses Kontos. `status`: `open` (Frist läuft), `accepted`, `done`, `expired`. `claimDeadline` in Serveruhr-Sekunden, nil bei älteren Gewinnen ohne Frist.
struct AdventWin: Identifiable, Equatable {
    let key: String
    let title: String
    let status: String
    let claimDeadline: Date?
    let needsAddress: Bool
    let sponsorName: String
    let linkUrl: String?
    let logoUrl: String?
    var id: String { key }
}

/// Adresse für den Versand eines Gewinns (nur der Admin kann sie lesen; der Server löscht sie nach der Lieferung).
struct AdventAddress: Equatable {
    var name = "", street = "", zip = "", city = "", country = "", note = ""
}

/// Admin-Sicht auf einen Gewinn: Stand, Adresse und KI-Entwurf.
struct AdventWinDetails: Equatable {
    let drawn: Bool
    let status: String
    let attempt: Int
    let winnerName: String
    let address: AdventAddress?
    let draft: String?
    let draftNeedsYou: Bool
}

/// Gesamter Topf: alle Lose und Teilnehmer (vom Server alle 2 Minuten neu gezählt).
struct AdventPot: Equatable { let tickets: Int; let participants: Int }

/// Nächster noch nicht gezogener Preis-Platz. `opensAt` = Zeitpunkt (Serveruhr), zu dem seine Tür öffnet; nil = Tür ist offen, Ziehung steht an.
struct AdventNextDraw: Equatable { let key: String; let door: Int; let title: String; let opensAt: Date? }

/// Serie: Türen in Folge, jeweils am eigenen Tag geholt; jede `every`. Tür bringt ein Zusatz-Los.
struct AdventStreak: Equatable { let length: Int; let every: Int }

/// Quizfrage einer Quiz-Tür: Frage, Antworten, Nummer der richtigen und Erklärung (jeweils Deutsch, Englisch). Bringt keine Lose.
struct AdventQuiz {
    let question: (de: String, en: String)
    let options: [(de: String, en: String)]
    let correct: Int
    let explain: (de: String, en: String)
}

/// Spruch einer Tür mit seiner Art (`tip`, `fact`, `mission`, `quiz`); bei `quiz` zusätzlich die Frage.
struct AdventSaying { let de: String; let en: String; let kind: String; var quiz: AdventQuiz? = nil }

/// Lostopf-Stand des Kontos (Server `getAdventState`).
struct AdventState: Equatable {
    var prizes: [AdventPrize] = []
    /// Preise, die dieses Konto gewonnen hat (Platz, Titel).
    var wonKeys: [String] = []
    /// Gewinne dieses Kontos mit Frist und Status (Annehmen/Weitergeben).
    var wins: [AdventWin] = []
    var tickets: Set<Int> = []
    var eligible = false
    /// `AGE` (unter 14) oder `GUARDIAN` (Zustimmung der Eltern fehlt); nil = berechtigt.
    var reason: String?
    var openUpTo = 0
    /// Alle Lose dieses Kontos inklusive Bonus-Losen (Bonus-Tür, Serie).
    var totalTickets = 0
    var pot: AdventPot?
    var nextDraw: AdventNextDraw?
    var streak: AdventStreak?
    /// Türen, hinter denen eine Werbung zwei Lose bringt.
    var bonusDoors: Set<Int> = []
    /// Serveruhr minus Geräteuhr (Sekunden) beim Abruf, damit der Countdown nicht von der Geräteuhr abhängt.
    var clockOffset: TimeInterval = 0
}

/// Fehler der Lostopf-Funktionen mit dem vom Server genannten Grund (z. B. NOT_OPEN, HAS_TICKET, DAILY, AGE, GUARDIAN).
struct AdventError: Error { let reason: String? }

/// Adventskalender-Lostopf. Alles entscheidet der Server (`advent.js`): Teilnahme, Türdatum, Reservierung der Werbe-Kennung und
/// die Gutschrift des Loses nach der signaturgeprüften Werbung. Die App zeigt nur Zustand und Knöpfe. Spiegel zu Android `AdventRepository`.
final class AdventRepository {
    static let shared = AdventRepository()
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        do {
            return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
        } catch {
            let details = (error as NSError).userInfo[FunctionsErrorDetailsKey] as? [String: Any]
            throw AdventError(reason: details?["reason"] as? String)
        }
    }

    func state() async throws -> AdventState {
        let result = try await call("getAdventState")
        let tickets = (result["tickets"] as? [NSNumber] ?? []).map { $0.intValue }
        let prizes = (result["prizes"] as? [[String: Any]] ?? []).compactMap { row -> AdventPrize? in
            guard let key = row["key"] as? String else { return nil }
            var prize = AdventPrize(key: key, door: (row["door"] as? NSNumber)?.intValue ?? 0, title: row["title"] as? String ?? "", imageUrl: row["imageUrl"] as? String)
            prize.sponsorName = row["sponsorName"] as? String ?? ""
            prize.linkUrl = (row["linkUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            prize.logoUrl = (row["logoUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            prize.needsAddress = row["needsAddress"] as? Bool ?? true
            prize.autoReply = row["autoReply"] as? Bool ?? false
            return prize
        }
        let wins = (result["won"] as? [[String: Any]] ?? []).compactMap { row -> AdventWin? in
            guard let key = row["key"] as? String else { return nil }
            return AdventWin(
                key: key, title: row["title"] as? String ?? "", status: row["status"] as? String ?? "open",
                claimDeadline: (row["claimDeadline"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) },
                needsAddress: row["needsAddress"] as? Bool ?? true, sponsorName: row["sponsorName"] as? String ?? "",
                linkUrl: (row["linkUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }, logoUrl: (row["logoUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
        var state = AdventState(prizes: prizes, wonKeys: wins.map(\.key), wins: wins, tickets: Set(tickets), eligible: result["eligible"] as? Bool ?? false, reason: result["reason"] as? String, openUpTo: (result["openUpTo"] as? NSNumber)?.intValue ?? 0)
        state.totalTickets = (result["totalTickets"] as? NSNumber)?.intValue ?? tickets.count
        if let pot = result["pot"] as? [String: Any] {
            state.pot = AdventPot(tickets: (pot["tickets"] as? NSNumber)?.intValue ?? 0, participants: (pot["participants"] as? NSNumber)?.intValue ?? 0)
        }
        if let next = result["nextDraw"] as? [String: Any], let key = next["key"] as? String {
            let opens = (next["opensAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
            state.nextDraw = AdventNextDraw(key: key, door: (next["door"] as? NSNumber)?.intValue ?? 0, title: next["title"] as? String ?? "", opensAt: opens)
        }
        if let streak = result["streak"] as? [String: Any] {
            state.streak = AdventStreak(length: (streak["length"] as? NSNumber)?.intValue ?? 0, every: (streak["every"] as? NSNumber)?.intValue ?? 5)
        }
        state.bonusDoors = Set((result["bonusDoors"] as? [NSNumber] ?? []).map { $0.intValue })
        if let serverNow = (result["serverNow"] as? NSNumber)?.doubleValue { state.clockOffset = serverNow / 1000 - Date().timeIntervalSince1970 }
        return state
    }

    private static func pair(_ value: Any?) -> (de: String, en: String)? {
        guard let map = value as? [String: Any], let de = map["de"] as? String, let en = map["en"] as? String else { return nil }
        return (de, en)
    }

    private static func quiz(_ map: [String: Any]?) -> AdventQuiz? {
        guard let map, let question = pair(map["question"]), let explain = pair(map["explain"]), let correct = (map["correct"] as? NSNumber)?.intValue else { return nil }
        let options = (map["options"] as? [Any] ?? []).compactMap { pair($0) }
        guard options.count >= 2, options.indices.contains(correct) else { return nil }
        return AdventQuiz(question: question, options: options, correct: correct, explain: explain)
    }

    /// Admin: Preis eines Platzes setzen (Titel, optional JPEG-Foto). Weitere Felder nur, wenn angegeben; der Server behält den Rest.
    func setPrize(key: String, title: String, jpeg: Data?, sponsorName: String? = nil, linkUrl: String? = nil, logo: Data? = nil, needsAddress: Bool? = nil, autoReply: Bool? = nil) async throws {
        var data: [String: Any] = ["key": key, "title": title]
        if let jpeg { data["imageBase64"] = jpeg.base64EncodedString() }
        if let logo { data["logoBase64"] = logo.base64EncodedString() }
        if let sponsorName { data["sponsorName"] = sponsorName }
        if let linkUrl { data["linkUrl"] = linkUrl }
        if let needsAddress { data["needsAddress"] = needsAddress }
        if let autoReply { data["autoReply"] = autoReply }
        _ = try await call("setAdventPrize", data)
    }

    /// Gewinner nimmt an (mit Adresse) oder gibt weiter (der Server lost sofort neu aus).
    func respondWin(key: String, accept: Bool, address: AdventAddress? = nil) async throws {
        var data: [String: Any] = ["key": key, "action": accept ? "accept" : "pass"]
        if let address { data["address"] = ["name": address.name, "street": address.street, "zip": address.zip, "city": address.city, "country": address.country, "note": address.note] }
        _ = try await call("respondAdventWin", data)
    }

    /// Admin: KI stellt Fragen zum Preis.
    func prizeQuestions(key: String) async throws -> [String] {
        (try await call("adventPrizeQuestions", ["key": key])["questions"] as? [String]) ?? []
    }

    /// Admin: Antworten auf die KI-Fragen speichern (Briefing für die KI-Antworten im Gewinner-Chat).
    func saveBriefing(key: String, answers: [(q: String, a: String)]) async throws {
        _ = try await call("saveAdventPrizeBriefing", ["key": key, "answers": answers.map { ["q": $0.q, "a": $0.a] }])
    }

    /// Admin: Stand des Gewinns mit Adresse und KI-Entwurf.
    func winDetails(key: String) async throws -> AdventWinDetails {
        let r = try await call("adventWinnerDetails", ["key": key])
        var address: AdventAddress?
        if let a = r["address"] as? [String: Any] {
            address = AdventAddress(name: a["name"] as? String ?? "", street: a["street"] as? String ?? "", zip: a["zip"] as? String ?? "", city: a["city"] as? String ?? "", country: a["country"] as? String ?? "", note: a["note"] as? String ?? "")
        }
        let draft = r["draft"] as? [String: Any]
        return AdventWinDetails(
            drawn: r["drawn"] as? Bool ?? false, status: r["status"] as? String ?? "open", attempt: (r["attempt"] as? NSNumber)?.intValue ?? 1,
            winnerName: r["winnerName"] as? String ?? "", address: address, draft: (draft?["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }, draftNeedsYou: draft?["escalate"] as? Bool ?? false
        )
    }

    /// Admin: KI-Entwurf (optional bearbeitet) im Gewinner-Chat senden.
    func sendDraft(key: String, text: String?) async throws {
        var data: [String: Any] = ["key": key]
        if let text { data["text"] = text }
        _ = try await call("sendAdventDraft", data)
    }

    /// Admin: Gewinn ist geliefert, die Adresse wird gelöscht.
    func confirmDelivered(key: String) async throws { _ = try await call("confirmAdventDelivered", ["key": key]) }

    /// Admin: Platz jetzt neu auslosen (der bisherige Gewinner bleibt ausgeschlossen). Liefert den Namen des neuen Gewinners.
    func redraw(key: String) async throws -> (winner: String, notified: Bool) {
        let result = try await call("adminRedrawAdventWinner", ["key": key])
        return (result["winnerName"] as? String ?? "", result["notified"] as? Bool ?? false)
    }

    /// Admin: Gewinner für einen Platz ziehen. Liefert den Namen des Gewinners und ob die Push-Nachricht gesendet wurde.
    func draw(key: String) async throws -> (winner: String, notified: Bool, participants: Int) {
        let result = try await call("drawAdventWinner", ["key": key])
        return (result["winnerName"] as? String ?? "", result["notified"] as? Bool ?? false, (result["participants"] as? NSNumber)?.intValue ?? 0)
    }

    /// Liefert die einmalige Kennung, die der Werbung als Zusatzdaten (SSV) mitgegeben wird.
    func reserve(day: Int) async throws -> String {
        guard let nonce = try await call("reserveAdventTicket", ["day": day])["nonce"] as? String else { throw AdventError(reason: nil) }
        return nonce
    }

    /// KI-Spruch der Tür (Deutsch, Englisch, Art) – nil, wenn die KI nicht verfügbar ist.
    func saying(day: Int) async throws -> AdventSaying? {
        let result = try await call("adventSaying", ["day": day])
        guard let de = result["de"] as? String, let en = result["en"] as? String, !de.isEmpty, !en.isEmpty else { return nil }
        return AdventSaying(de: de, en: en, kind: result["kind"] as? String ?? "tip", quiz: Self.quiz(result["quiz"] as? [String: Any]))
    }
}
