import Foundation
import FirebaseFunctions

/// V3: Ein Partner-Deal (Server: functions/sponsor-deals.js). Den Code gibt es nur nach dem Einlösen bzw. für den Sponsor selbst.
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
    /// Nur für den Sponsor (eigene Deals).
    var code: String?
    var claimCount: Int
    var maxClaims: Int

    init?(data: [String: Any]) {
        guard let id = data["id"] as? String, !id.isEmpty, let title = data["title"] as? String else { return nil }
        self.id = id
        self.title = title
        sponsorName = data["sponsorName"] as? String ?? ""
        description = data["description"] as? String ?? ""
        linkUrl = SponsorLink.url(data["linkUrl"] as? String)?.absoluteString
        plusOnly = data["plusOnly"] as? Bool ?? false
        expiresAtEpochMillis = (data["expiresAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        remaining = (data["remaining"] as? NSNumber)?.intValue ?? 0
        active = data["active"] as? Bool ?? true
        claimed = data["claimed"] as? Bool ?? false
        code = data["code"] as? String
        claimCount = (data["claimCount"] as? NSNumber)?.intValue ?? 0
        maxClaims = (data["maxClaims"] as? NSNumber)?.intValue ?? 0
    }

    var expiresText: String {
        let date = Date(timeIntervalSince1970: TimeInterval(expiresAtEpochMillis) / 1000)
        return featureText("Gültig bis ", "Valid until ") + date.formatted(date: .abbreviated, time: .omitted)
    }
}

/// Zugriff auf die Partner-Deals (nur Cloud Functions, keine direkten Firestore-Zugriffe).
final class SponsorDealsRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func list() async throws -> (deals: [SponsorDeal], isPlus: Bool) {
        let data = try await call("listSponsorDeals")
        let rows = data["deals"] as? [[String: Any]] ?? []
        return (rows.compactMap(SponsorDeal.init(data:)), data["isPlus"] as? Bool ?? false)
    }

    func claim(_ id: String) async throws -> (code: String, linkUrl: String?) {
        let data = try await call("claimSponsorDeal", ["dealId": id])
        return (data["code"] as? String ?? "", SponsorLink.url(data["linkUrl"] as? String)?.absoluteString)
    }

    func mine() async throws -> (deals: [SponsorDeal], canCreate: Bool) {
        let data = try await call("getMySponsorDeals")
        let rows = data["deals"] as? [[String: Any]] ?? []
        return (rows.compactMap(SponsorDeal.init(data:)), data["canCreate"] as? Bool ?? false)
    }

    func create(title: String, description: String, code: String, linkUrl: String?, days: Int, maxClaims: Int, plusOnly: Bool) async throws {
        var payload: [String: Any] = ["title": title, "description": description, "code": code, "days": days, "maxClaims": maxClaims, "plusOnly": plusOnly]
        if let linkUrl, !linkUrl.isEmpty { payload["linkUrl"] = linkUrl }
        _ = try await call("createSponsorDeal", payload)
    }

    func delete(_ id: String) async throws {
        _ = try await call("deleteSponsorDeal", ["dealId": id])
    }
}

/// Verständliche Texte zu den Fehlergründen des Servers (`details.reason`).
enum SponsorDealError {
    static func text(_ error: Error) -> String {
        let reason = ((error as NSError).userInfo[FunctionsErrorDetailsKey] as? [String: Any])?["reason"] as? String
        switch reason {
        case "PLUS_REQUIRED": return featureText("Dieser Deal ist für dein Konto nicht verfügbar.", "This deal is not available for your account.")
        case "DEAL_INACTIVE": return featureText("Der Deal ist abgelaufen oder vergriffen.", "This deal has expired or is sold out.")
        case "DEAL_GONE": return featureText("Diesen Deal gibt es nicht mehr.", "This deal no longer exists.")
        case "TOO_MANY_DEALS": return featureText("Du hast schon die höchste Zahl aktiver Deals.", "You already have the maximum number of active deals.")
        case "INVALID_TITLE": return featureText("Der Titel braucht 3 bis 60 Zeichen.", "The title needs 3 to 60 characters.")
        case "INVALID_CODE": return featureText("Der Code braucht 3–40 Zeichen (Buchstaben, Ziffern, - _ .).", "The code needs 3–40 characters (letters, digits, - _ .).")
        case "INVALID_LINK": return featureText("Der Link muss mit https:// beginnen.", "The link must start with https://.")
        case "INVALID_DAYS": return featureText("Laufzeit 1 bis 90 Tage.", "Duration 1 to 90 days.")
        case "INVALID_MAX": return featureText("Kontingent 1 bis 100.000.", "Quota 1 to 100,000.")
        case "SPONSOR_NOT_APPROVED", "NOT_SPONSOR": return featureText("Nur für freigeschaltete Sponsoren.", "Only for approved sponsors.")
        default: return featureText("Das hat nicht geklappt. Bitte später erneut versuchen.", "That did not work. Please try again later.")
        }
    }
}
