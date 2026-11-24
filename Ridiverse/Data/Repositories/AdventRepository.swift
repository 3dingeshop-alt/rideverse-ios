import Foundation
import FirebaseFunctions

/// Ein Preis hinter einer Tür (Advents-Sonntage, Heiligabend): Titel und Foto, vom Admin gepflegt.
struct AdventPrize: Identifiable, Equatable {
    let key: String
    let door: Int
    let title: String
    let imageUrl: String?
    var id: String { key }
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
            return AdventPrize(key: key, door: (row["door"] as? NSNumber)?.intValue ?? 0, title: row["title"] as? String ?? "", imageUrl: row["imageUrl"] as? String)
        }
        let won = (result["won"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }
        var state = AdventState(prizes: prizes, wonKeys: won, tickets: Set(tickets), eligible: result["eligible"] as? Bool ?? false, reason: result["reason"] as? String, openUpTo: (result["openUpTo"] as? NSNumber)?.intValue ?? 0)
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

    /// Admin: Preis eines Platzes setzen (Titel, optional JPEG-Foto).
    func setPrize(key: String, title: String, jpeg: Data?) async throws {
        var data: [String: Any] = ["key": key, "title": title]
        if let jpeg { data["imageBase64"] = jpeg.base64EncodedString() }
        _ = try await call("setAdventPrize", data)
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
