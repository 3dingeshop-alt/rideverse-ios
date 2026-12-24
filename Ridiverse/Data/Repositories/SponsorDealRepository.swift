import Foundation
import FirebaseFunctions

/// Ein Partner-Vorteil (Server: functions/sponsor-deals.js). `code`, `claimCount` und `maxClaims` liefert nur
/// `getMySponsorDeals`; die öffentliche Liste enthält nie Codes.
struct SponsorDeal: Identifiable, Equatable {
    let id: String
    let sponsorName: String
    let title: String
    let description: String
    let linkUrl: String?
    let plusOnly: Bool
    let expiresAtEpochMillis: Int64
    let remaining: Int
    let active: Bool
    var claimed: Bool
    let code: String?
    let claimCount: Int
    let maxClaims: Int

    var expiresAt: Date { Date(timeIntervalSince1970: TimeInterval(expiresAtEpochMillis) / 1000) }

    init?(data: [String: Any]) {
        guard let id = data["id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        sponsorName = data["sponsorName"] as? String ?? ""
        title = data["title"] as? String ?? ""
        description = data["description"] as? String ?? ""
        linkUrl = data["linkUrl"] as? String
        plusOnly = data["plusOnly"] as? Bool ?? false
        expiresAtEpochMillis = (data["expiresAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        remaining = max(0, (data["remaining"] as? NSNumber)?.intValue ?? 0)
        active = data["active"] as? Bool ?? false
        claimed = data["claimed"] as? Bool ?? false
        code = data["code"] as? String
        claimCount = max(0, (data["claimCount"] as? NSNumber)?.intValue ?? 0)
        maxClaims = max(0, (data["maxClaims"] as? NSNumber)?.intValue ?? 0)
    }
}

struct SponsorDealDraft {
    let title: String
    let description: String
    let code: String
    let linkUrl: String
    let days: Int
    let maxClaims: Int
}

/// Partner-Vorteile über Cloud Functions (europe-west3). Kontingent, Ablauf und Rechte entscheidet allein der Server.
struct SponsorDealRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    /// Aktive Vorteile. Vorteile mit der früheren Plus-Einschränkung werden nur gezeigt, wenn das Konto sie einlösen kann.
    func list() async throws -> [SponsorDeal] {
        let payload: [String: Any] = [:]
        let result = try await functions.httpsCallable("listSponsorDeals").call(payload)
        let data = result.data as? [String: Any] ?? [:]
        let isPlus = data["isPlus"] as? Bool ?? false
        return (data["deals"] as? [[String: Any]] ?? [])
            .compactMap { SponsorDeal(data: $0) }
            .filter { !$0.plusOnly || isPlus || $0.claimed }
    }

    /// Liefert den Code. Der Server zählt jede Person nur einmal, erneutes Abrufen ist kostenlos.
    func claim(dealId: String) async throws -> String {
        let result = try await functions.httpsCallable("claimSponsorDeal").call(["dealId": dealId])
        guard let code = (result.data as? [String: Any])?["code"] as? String, !code.isEmpty else {
            throw URLError(.badServerResponse)
        }
        return code
    }

    func mine() async throws -> (deals: [SponsorDeal], canCreate: Bool, maxActive: Int) {
        let payload: [String: Any] = [:]
        let result = try await functions.httpsCallable("getMySponsorDeals").call(payload)
        let data = result.data as? [String: Any] ?? [:]
        return ((data["deals"] as? [[String: Any]] ?? []).compactMap { SponsorDeal(data: $0) },
                data["canCreate"] as? Bool ?? false,
                (data["maxActive"] as? NSNumber)?.intValue ?? 5)
    }

    func create(_ draft: SponsorDealDraft) async throws {
        var payload: [String: Any] = [
            "title": draft.title, "description": draft.description, "code": draft.code,
            "days": draft.days, "maxClaims": draft.maxClaims,
        ]
        if !draft.linkUrl.isEmpty { payload["linkUrl"] = draft.linkUrl }
        _ = try await functions.httpsCallable("createSponsorDeal").call(payload)
    }

    func delete(dealId: String) async throws {
        _ = try await functions.httpsCallable("deleteSponsorDeal").call(["dealId": dealId])
    }
}
