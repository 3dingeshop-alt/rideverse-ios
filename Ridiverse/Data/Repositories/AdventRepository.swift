import Foundation
import FirebaseFunctions

/// Lostopf-Stand des Kontos (Server `getAdventState`).
struct AdventState: Equatable {
    var tickets: Set<Int> = []
    var eligible = false
    /// `AGE` (unter 14) oder `GUARDIAN` (Zustimmung der Eltern fehlt); nil = berechtigt.
    var reason: String?
    var openUpTo = 0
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
        return AdventState(tickets: Set(tickets), eligible: result["eligible"] as? Bool ?? false, reason: result["reason"] as? String, openUpTo: (result["openUpTo"] as? NSNumber)?.intValue ?? 0)
    }

    /// Liefert die einmalige Kennung, die der Werbung als Zusatzdaten (SSV) mitgegeben wird.
    func reserve(day: Int) async throws -> String {
        guard let nonce = try await call("reserveAdventTicket", ["day": day])["nonce"] as? String else { throw AdventError(reason: nil) }
        return nonce
    }

    /// KI-Spruch der Tür (Deutsch, Englisch) – nil, wenn die KI nicht verfügbar ist.
    func saying(day: Int) async throws -> (de: String, en: String)? {
        let result = try await call("adventSaying", ["day": day])
        guard let de = result["de"] as? String, let en = result["en"] as? String, !de.isEmpty, !en.isEmpty else { return nil }
        return (de, en)
    }
}
