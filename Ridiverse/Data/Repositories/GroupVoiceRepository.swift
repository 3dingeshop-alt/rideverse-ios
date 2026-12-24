import Foundation
import FirebaseFunctions

/// Antwort von `getGroupVoiceState`. `reason`: ok · disabled · not-member · not-configured · limit-month · limit-day.
struct GroupVoiceState: Equatable {
    let available: Bool
    let reason: String
}

/// Antwort von `getGroupVoiceToken`. Der Token gilt nur zum Beitreten (ca. 10 Minuten).
struct GroupVoiceToken {
    let url: String
    let token: String
    let room: String
    let expiresAt: Double
}

/// Fehler beim Voice-Chat mit freundlichem Text. Die Entscheidung trifft immer der Server (`details.reason`).
struct GroupVoiceError: LocalizedError {
    let reason: String

    var errorDescription: String? {
        switch reason {
        case "NOT_MEMBER": return featureText("Du bist nicht (mehr) Mitglied dieser Gruppe.", "You are no longer a member of this group.")
        case "VOICE_DISABLED", "VOICE_NOT_CONFIGURED": return featureText("Der Funk ist bald verfügbar.", "Voice chat is coming soon.")
        case "VOICE_LIMIT_MONTH", "limit-month": return featureText("Das kostenlose Funk-Kontingent aller Gruppen ist für diesen Monat aufgebraucht. Am 1. geht es weiter.", "The free voice allowance shared by all groups is used up for this month. It resets on the 1st.")
        case "VOICE_LIMIT_DAY", "limit-day": return featureText("Eure Gruppe hat heute genug gefunkt. Morgen geht es weiter.", "Your group has used its voice time for today. It resets tomorrow.")
        case "VOICE_FULL": return featureText("Der Funk ist voll (höchstens 8 Personen).", "Voice chat is full (8 people at most).")
        case "RATE_LIMIT": return featureText("Zu viele Versuche. Bitte warte einen Moment.", "Too many attempts. Please wait a moment.")
        default: return featureText("Keine Verbindung zum Funk. Bitte versuche es erneut.", "Could not reach voice chat. Please try again.")
        }
    }
}

/// Zugriff auf die Voice-Chat-Callables (`getGroupVoiceState`, `getGroupVoiceToken`). Kein Firestore-Zugriff.
final class GroupVoiceRepository {
    static let shared = GroupVoiceRepository()
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    /// Immer zuerst aufrufen; den Token erst beim Tippen auf „Beitreten“ holen.
    func state(groupId: String) async throws -> GroupVoiceState {
        let data = try await call("getGroupVoiceState", groupId: groupId)
        return GroupVoiceState(available: data["available"] as? Bool ?? false, reason: data["reason"] as? String ?? "")
    }

    func token(groupId: String) async throws -> GroupVoiceToken {
        let data = try await call("getGroupVoiceToken", groupId: groupId)
        guard let url = data["url"] as? String, let token = data["token"] as? String, !url.isEmpty, !token.isEmpty else {
            throw GroupVoiceError(reason: "INVALID_RESPONSE")
        }
        return GroupVoiceToken(
            url: url,
            token: token,
            room: data["room"] as? String ?? groupId,
            expiresAt: (data["expiresAt"] as? NSNumber)?.doubleValue ?? 0
        )
    }

    private func call(_ name: String, groupId: String) async throws -> [String: Any] {
        do {
            let result = try await functions.httpsCallable(name).call(["groupId": groupId])
            return result.data as? [String: Any] ?? [:]
        } catch {
            throw GroupVoiceError(reason: CallableFailure(error).reason)
        }
    }
}
