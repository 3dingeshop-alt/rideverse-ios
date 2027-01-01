import Foundation
import UIKit
import FirebaseFunctions

/// Fehler der KI-Funktionen mit dem vom Server genannten Grund (z. B. PLUS_REQUIRED, CHAT_FULL, DAILY, WEEK_USED).
struct AiApiError: Error {
    let reason: String
    let text: String
    let resetAt: Double?

    /// Verständliche Meldung statt technischem Text; die Entscheidung liegt immer beim Server.
    var userMessage: String {
        switch reason {
        case "AI_UNAVAILABLE": return featureText("Die KI ist noch nicht verfügbar. Bitte später wieder versuchen.", "The AI is not available yet. Please try again later.")
        case "ai-incomplete": return featureText("Die Antwort konnte nicht abgeschlossen werden. Bitte stelle eine kürzere Frage.", "The answer could not be completed. Please ask a shorter question.")
        case "PLUS_REQUIRED": return featureText("Der KI-Chat wird gerade für alle vorbereitet. Bitte versuche es bald wieder.", "The AI chat is being prepared for everyone. Please try again soon.")
        case "IMAGES": return featureText("Deine drei Bilder sind für die nächsten Stunden verbraucht.", "Your three images are used up for the next few hours.")
        case "DAILY": return featureText("Das Tageslimit ist erreicht. Morgen geht es weiter.", "The daily limit is reached. Try again tomorrow.")
        case "BUDGET": return featureText("Die KI ist für heute ausgelastet. Morgen geht es weiter.", "The AI has reached its limit for today. Try again tomorrow.")
        case "AD_REQUIRED": return featureText("Vor dieser Nachricht kommt ein kurzes Werbevideo. Bitte sende sie noch einmal.", "A short video ad comes before this message. Please send it again.")
        case "AD_REWARD_PENDING": return featureText("Google hat das Video noch nicht bestätigt. Sende die Nachricht gleich noch einmal, du musst es nicht neu ansehen.", "Google has not confirmed the video yet. Send the message again in a moment, you do not need to watch it again.")
        case "ai-refused": return featureText("Dabei kann die KI nicht helfen. Bitte formuliere deine Frage anders.", "The AI cannot help with that. Please rephrase your question.")
        case "RATE": return featureText("Bitte einen Moment warten.", "Please wait a moment.")
        case "CHAT_FULL": return featureText("Dieser Chat ist voll. Setze ihn in einem neuen Chat fort.", "This chat is full. Continue it in a new chat.")
        case "WEEK_USED": return featureText("Diese Woche hast du deinen Versuch schon genutzt.", "You have already used this week's attempt.")
        case "TOO_SHORT": return featureText("Bitte beschreibe es etwas genauer.", "Please describe it in a bit more detail.")
        default: return text.isEmpty ? featureText("Das hat nicht geklappt. Bitte versuche es erneut.", "That did not work. Please try again.") : text
        }
    }
}

extension Error {
    var aiMessage: String {
        if let error = self as? AiApiError { return error.userMessage }
        return featureText("Keine Verbindung. Bitte versuche es erneut.", "No connection. Please try again.")
    }
}

struct AiStatus {
    var available = false
    var isPlus = false
    /// Chat für dieses Konto offen (ältere Server: nur Plus).
    var chatAvailable = false
    /// Braucht die nächste Nachricht ein Werbevideo? Nur zur Anzeige, geprüft wird beim Senden.
    var adForText = false
    var adForImage = false
    var chatTokenLimit = 4000
    var messageMaxChars = 1500
    var messagesLeftToday = 0
    var imagesLeft = 0
    var maxImagesPerMessage = 3
    var wishAvailable = false
    var wishNextAt: Double?
    var wishMinChars = 60
    var wishMaxChars = 1500
    var wishMaxImages = 2
    /// Offene Rückfrage der KI zum Vorschlag der Woche (nil = keine) und Nachrichten-Obergrenze.
    var wishFollowUp: String?
    var wishRound = 0
    var wishMaxMessages = 5
}

struct AiMessage: Identifiable, Equatable {
    let id = UUID()
    let role: String
    let text: String
}
struct AiChatSummary: Identifiable { let id: String; let title: String; let closed: Bool }
struct AiChatDetail { let id: String; let closed: Bool; let tokens: Int; let tokenLimit: Int; let messages: [AiMessage] }
struct AiReply { let chatId: String; let reply: String; let tokens: Int; let tokenLimit: Int; let closed: Bool }
/// Kurze Einschätzung zu einem Problem; `caseId` nur, wenn der Server den Fall gespeichert hat.
struct AiHint: Equatable { let answer: String; let caseId: String? }
struct AiSource: Identifiable { let url: URL; let title: String; var id: String { url.absoluteString } }
struct AiResearch { let answer: String; let sources: [AiSource] }
struct AiWishResult { let reply: String; let rewarded: Bool; let rewardHours: Int; let nextAt: Double; var pending = false; var followUp: String? = nil; var round = 0; var maxMessages = 5 }
/// Offener Vorschlag zur Prüfung durch den Inhaber (nur Admin). `recommendedHours` ist die Empfehlung der KI.
struct AiWishItem: Identifiable { let id: String; let category: String; let score: Int; let summary: String; let text: String; let imageCount: Int; let recommendedHours: Int; let user: String; let alreadyPlus: Bool }

/// Zugriff auf die KI-Cloud-Functions (Claude, nur serverseitig). Kontingente, Werbung und Rechte entscheidet der Server.
final class AiRepository {
    static let shared = AiRepository()
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        do {
            let callable = functions.httpsCallable(name)
            callable.timeoutInterval = 110
            return try await callable.call(data).data as? [String: Any] ?? [:]
        } catch {
            let nsError = error as NSError
            let details = nsError.userInfo[FunctionsErrorDetailsKey] as? [String: Any] ?? [:]
            let reason = (details["reason"] as? String) ?? ""
            if nsError.domain == FunctionsErrorDomain {
                throw AiApiError(reason: reason.isEmpty ? "ERROR" : reason, text: nsError.localizedDescription, resetAt: (details["resetAt"] as? NSNumber)?.doubleValue ?? (details["nextAt"] as? NSNumber)?.doubleValue)
            }
            throw error
        }
    }
    private func int(_ d: [String: Any], _ key: String) -> Int { (d[key] as? NSNumber)?.intValue ?? 0 }
    private func double(_ d: [String: Any], _ key: String) -> Double? { (d[key] as? NSNumber)?.doubleValue }
    private func rows(_ d: [String: Any], _ key: String) -> [[String: Any]] { (d[key] as? [[String: Any]]) ?? [] }

    func status() async throws -> AiStatus {
        let d = try await call("aiStatus")
        let wish = d["wish"] as? [String: Any] ?? [:]
        let ads = d["ads"] as? [String: Any] ?? [:]
        let followUp = wish["followUp"] as? [String: Any] ?? [:]
        let question = (followUp["question"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return AiStatus(
            available: d["available"] as? Bool ?? false, isPlus: false,
            chatAvailable: d["chatAvailable"] as? Bool ?? false,
            adForText: ads["text"] as? Bool ?? false, adForImage: ads["image"] as? Bool ?? false,
            chatTokenLimit: int(d, "chatTokenLimit"), messageMaxChars: int(d, "messageMaxChars"),
            messagesLeftToday: int(d, "messagesLeftToday"), imagesLeft: int(d, "imagesLeft"), maxImagesPerMessage: int(d, "maxImagesPerMessage"),
            wishAvailable: wish["available"] as? Bool ?? false, wishNextAt: double(wish, "nextAt"),
            wishMinChars: int(wish, "minChars"), wishMaxChars: int(wish, "maxChars"), wishMaxImages: int(wish, "maxImages"),
            wishFollowUp: question, wishRound: int(followUp, "round"), wishMaxMessages: int(followUp, "maxMessages") > 0 ? int(followUp, "maxMessages") : 5)
    }

    func send(chatId: String?, text: String, images: [String], adNonce: String? = nil) async throws -> AiReply {
        var payload: [String: Any] = ["text": text, "images": images]
        if let chatId { payload["chatId"] = chatId }
        if let adNonce { payload["adTried"] = true; if !adNonce.isEmpty { payload["adRewardNonce"] = adNonce } }
        let d = try await call("aiChatSend", payload)
        return AiReply(chatId: d["chatId"] as? String ?? "", reply: d["reply"] as? String ?? "", tokens: int(d, "tokens"), tokenLimit: int(d, "tokenLimit"), closed: d["closed"] as? Bool ?? false)
    }

    func chats() async throws -> [AiChatSummary] {
        rows(try await call("aiChatList"), "chats").map { AiChatSummary(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "", closed: $0["closed"] as? Bool ?? false) }
    }

    func chat(id: String) async throws -> AiChatDetail {
        let d = try await call("aiChatGet", ["chatId": id])
        return AiChatDetail(id: d["id"] as? String ?? id, closed: d["closed"] as? Bool ?? false, tokens: int(d, "tokens"), tokenLimit: int(d, "tokenLimit"),
                            messages: rows(d, "messages").map { AiMessage(role: $0["role"] as? String ?? "", text: $0["text"] as? String ?? "") })
    }

    func delete(id: String) async throws { _ = try await call("aiChatDelete", ["chatId": id]) }
    func continueChat(id: String) async throws -> String { try await call("aiChatContinue", ["chatId": id])["chatId"] as? String ?? "" }

    /// Kurze Grundantwort zum Problem (auch kostenlos); Tageslimit und Zwischenspeicher liegen auf dem Server.
    func problemHint(category: String, brand: String, model: String, text: String, lang: String, adNonce: String? = nil) async throws -> AiHint {
        var data: [String: Any] = ["category": category, "brand": brand, "model": model, "text": text, "lang": lang]
        if let adNonce { data["adTried"] = true; if !adNonce.isEmpty { data["adRewardNonce"] = adNonce } }
        let d = try await call("aiProblemHint", data)
        return AiHint(answer: d["answer"] as? String ?? "", caseId: (d["caseId"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    /// Websuche zum gespeicherten Fall, mit Quellen. Tageslimit auf dem Server; bekannte Ergebnisse kommen sofort.
    func researchCase(id: String, adNonce: String? = nil) async throws -> AiResearch {
        var data: [String: Any] = ["caseId": id]
        if let adNonce { data["adTried"] = true; if !adNonce.isEmpty { data["adRewardNonce"] = adNonce } }
        let d = try await call("aiCaseResearch", data)
        let sources = rows(d, "sources").compactMap { row -> AiSource? in
            guard let url = URL(string: row["url"] as? String ?? ""), url.scheme == "https" else { return nil }
            let title = row["title"] as? String ?? ""
            return AiSource(url: url, title: title.isEmpty ? (url.host ?? url.absoluteString) : title)
        }
        return AiResearch(answer: d["answer"] as? String ?? "", sources: sources)
    }

    func rateCase(id: String, helped: Bool) async throws { _ = try await call("aiCaseFeedback", ["caseId": id, "helped": helped]) }

    /// `followUp` = Antwort auf eine Rückfrage der KI (höchstens `wishMaxMessages` Nachrichten insgesamt; der Server entscheidet).
    func submitWish(text: String, images: [String], followUp: Bool = false) async throws -> AiWishResult {
        let d = try await call("aiWishSubmit", ["text": text, "images": images, "followUp": followUp])
        let question = (d["followUp"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return AiWishResult(reply: d["reply"] as? String ?? "", rewarded: d["rewarded"] as? Bool ?? false, rewardHours: int(d, "rewardHours"), nextAt: double(d, "nextAt") ?? 0, pending: d["pending"] as? Bool ?? false,
                             followUp: question, round: int(d, "round"), maxMessages: int(d, "maxMessages") > 0 ? int(d, "maxMessages") : 5)
    }

    func reviewList() async throws -> [AiWishItem] {
        rows(try await call("aiWishReviewList"), "items").map {
            AiWishItem(id: $0["id"] as? String ?? "", category: $0["category"] as? String ?? "", score: int($0, "score"), summary: $0["summary"] as? String ?? "", text: $0["text"] as? String ?? "", imageCount: int($0, "imageCount"), recommendedHours: int($0, "recommendedHours"), user: $0["user"] as? String ?? "", alreadyPlus: $0["alreadyPlus"] as? Bool ?? false)
        }
    }

    func reviewDecide(id: String, approve: Bool, hours: Int) async throws { _ = try await call("aiWishReviewDecide", ["id": id, "approve": approve, "hours": hours]) }
}

/// Bereitet ein Foto für die KI vor: längste Kante höchstens 1280 px, JPEG unter 1,4 MB (Server erlaubt 1,5 MB). Nichts wird gespeichert.
enum AiImageEncoder {
    static func encode(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let maxEdge: CGFloat = 1280
        let scale = min(1, maxEdge / max(image.size.width, image.size.height))
        let target = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        var quality: CGFloat = 0.82
        while quality >= 0.32 {
            if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count <= 1_400_000 { return jpeg.base64EncodedString() }
            quality -= 0.1
        }
        return nil
    }
}
