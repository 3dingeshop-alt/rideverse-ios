import Foundation
import FirebaseFunctions

/// Stand des Einladens für dieses Konto (Server `getInviteInfo`).
struct InviteInfo: Equatable {
    let code: String
    let dailyLimit: Int
    let usedToday: Int
    let invitedTotal: Int
    /// Dieses Konto hat schon einen Code eingelöst.
    let redeemed: Bool
    /// Dieses Konto darf noch einen Code einlösen (neu genug, noch nie eingelöst).
    let canRedeem: Bool
    /// Ende des Einladungs-Plus (Serveruhr) oder nil.
    let plusUntil: Date?
}

struct InviteRedeemResult { let plusGranted: Bool; let plusUntil: Date? }

/// Fehler beim Einladen mit dem vom Server genannten Grund (z. B. CODE_UNKNOWN, SAME_DEVICE, INVITER_LIMIT).
struct InviteError: Error { let reason: String? }

/// Freunde einladen: Beide Seiten bekommen 24 Stunden Plus. Alles entscheidet der Server (`advent-invites.js`): Code, Tageslimit,
/// Geräte- und Standortprüfung, Vergabe. Die App liefert nur den Code und die Prüfwerte `InviteDeviceSignals`. Spiegel zu Android `InviteRepository`.
final class InviteRepository {
    static let shared = InviteRepository()
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any]) async throws -> [String: Any] {
        do {
            return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
        } catch {
            let details = (error as NSError).userInfo[FunctionsErrorDetailsKey] as? [String: Any]
            throw InviteError(reason: details?["reason"] as? String)
        }
    }

    private func signals(deviceHash: String?, cell: String?) -> [String: Any] {
        var data: [String: Any] = [:]
        if let deviceHash { data["deviceHash"] = deviceHash }
        if let cell { data["cell"] = cell }
        return data
    }

    func info(deviceHash: String?, cell: String?) async throws -> InviteInfo {
        let r = try await call("getInviteInfo", signals(deviceHash: deviceHash, cell: cell))
        guard let code = r["code"] as? String else { throw InviteError(reason: nil) }
        return InviteInfo(
            code: code,
            dailyLimit: (r["dailyLimit"] as? NSNumber)?.intValue ?? 3,
            usedToday: (r["usedToday"] as? NSNumber)?.intValue ?? 0,
            invitedTotal: (r["invitedTotal"] as? NSNumber)?.intValue ?? 0,
            redeemed: r["redeemed"] as? Bool ?? false,
            canRedeem: r["canRedeem"] as? Bool ?? false,
            plusUntil: (r["plusUntil"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        )
    }

    func redeem(code: String, deviceHash: String?, cell: String?) async throws -> InviteRedeemResult {
        var data = signals(deviceHash: deviceHash, cell: cell)
        data["code"] = code
        let r = try await call("redeemInvite", data)
        return InviteRedeemResult(plusGranted: r["plusGranted"] as? Bool ?? false, plusUntil: (r["plusUntil"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) })
    }
}
