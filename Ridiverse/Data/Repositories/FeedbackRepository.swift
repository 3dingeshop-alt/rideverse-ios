import Foundation
import FirebaseFunctions

/// Ein Feedback-Eintrag, wie ihn nur der Admin sieht (`listFeedback`).
struct FeedbackEntry: Identifiable, Equatable {
    let id: String
    let user: String
    let text: String
    let category: String
    let platform: String
    let appVersion: String
    let createdAt: Double
    var status: String
}

/// Fehler der Feedback-Funktionen mit dem vom Server genannten Grund (z. B. TOO_SHORT, DAILY).
struct FeedbackApiError: Error {
    let reason: String

    var userMessage: String {
        switch reason {
        case "TOO_SHORT": return featureText("Bitte schreibe ein paar Worte mehr.", "Please write a few more words.")
        case "DAILY": return featureText("Für heute ist das Limit erreicht. Morgen kannst du wieder schreiben.", "Today's limit is reached. You can write again tomorrow.")
        default: return featureText("Das hat nicht geklappt. Bitte später noch einmal versuchen.", "That did not work. Please try again later.")
        }
    }
}

/// Feedback-Bereich: Alle Konten schreiben (`submitFeedback`), nur der Admin liest (`listFeedback`, `setFeedbackStatus`).
/// Rechte, Tageslimit und Speicherung entscheidet der Server; es gibt keinen direkten Firestore-Zugriff. Spiegel zu Android `FeedbackRepository`.
final class FeedbackRepository {
    static let shared = FeedbackRepository()
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        do {
            return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
        } catch {
            let nsError = error as NSError
            let details = nsError.userInfo[FunctionsErrorDetailsKey] as? [String: Any] ?? [:]
            throw FeedbackApiError(reason: (details["reason"] as? String) ?? "ERROR")
        }
    }

    func submit(text: String, category: String) async throws {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        _ = try await call("submitFeedback", ["text": text, "category": category, "platform": "ios", "appVersion": version])
    }

    func list() async throws -> [FeedbackEntry] {
        let rows = try await call("listFeedback")["items"] as? [[String: Any]] ?? []
        return rows.map {
            FeedbackEntry(id: $0["id"] as? String ?? "", user: $0["user"] as? String ?? "", text: $0["text"] as? String ?? "",
                          category: $0["category"] as? String ?? "other", platform: $0["platform"] as? String ?? "",
                          appVersion: $0["appVersion"] as? String ?? "", createdAt: ($0["createdAt"] as? NSNumber)?.doubleValue ?? 0,
                          status: $0["status"] as? String ?? "NEW")
        }
    }

    func setStatus(id: String, status: String) async throws {
        _ = try await call("setFeedbackStatus", ["id": id, "status": status])
    }
}
