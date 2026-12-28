import Foundation
import FirebaseFunctions

/// Kontostatus und Freischaltanträge. Alles entscheidet der Server (`functions/account-status.js`).
struct AccountStatus {
    struct Entry: Identifiable {
        let id: Int
        let date: Date
        let points: Int
        let reason: String
    }

    let level: String
    let banReason: String
    let entries: [Entry]
    /// `OPEN`, `APPROVED`, `REJECTED` oder leer (noch nie beantragt).
    let requestStatus: String

    var title: String {
        switch level {
        case "MEDIUM": return featureText("Mittel", "Fair")
        case "BAD": return featureText("Schlecht", "Poor")
        case "BLOCKED": return featureText("Gesperrt", "Blocked")
        default: return featureText("Gut", "Good")
        }
    }

    init(data: [String: Any]) {
        level = data["level"] as? String ?? "GOOD"
        banReason = data["banReason"] as? String ?? ""
        entries = Self.entries(data["entries"])
        requestStatus = (data["request"] as? [String: Any])?["status"] as? String ?? ""
    }

    static func entries(_ value: Any?) -> [Entry] {
        (value as? [[String: Any]] ?? []).enumerated().map { index, row in
            Entry(id: index, date: Date(timeIntervalSince1970: ((row["atEpochMillis"] as? NSNumber)?.doubleValue ?? 0) / 1000),
                  points: (row["points"] as? NSNumber)?.intValue ?? 0, reason: row["reason"] as? String ?? "")
        }
    }
}

struct UnblockRequest: Identifiable {
    var id: String { uid }
    let uid: String
    let username: String
    let message: String
    let level: String
    let banReason: String
    let entries: [AccountStatus.Entry]
}

final class AccountStatusRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    /// Der erste Aufruf schaltet den Kontostatus für dieses Konto frei.
    func status() async throws -> AccountStatus {
        let result = try await functions.httpsCallable("getAccountStatus").call(["deviceKey": DeviceIdentity.key])
        return AccountStatus(data: result.data as? [String: Any] ?? [:])
    }

    func requestUnblock(_ message: String) async throws {
        _ = try await functions.httpsCallable("requestUnblock").call(["message": message])
    }

    func openRequests() async throws -> [UnblockRequest] {
        let result = try await functions.httpsCallable("listUnblockRequests").call()
        return ((result.data as? [String: Any])?["requests"] as? [[String: Any]] ?? []).compactMap { row in
            guard let uid = row["uid"] as? String else { return nil }
            return UnblockRequest(uid: uid, username: row["username"] as? String ?? "", message: row["message"] as? String ?? "",
                                  level: row["level"] as? String ?? "", banReason: row["banReason"] as? String ?? "",
                                  entries: AccountStatus.entries(row["entries"]))
        }
    }

    func decide(uid: String, approve: Bool) async throws {
        _ = try await functions.httpsCallable("decideUnblockRequest").call(["uid": uid, "approve": approve])
    }
}
