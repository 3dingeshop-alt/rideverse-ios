import Foundation

/// Kurzes Video mit Prämie vor jeder dritten Nachricht (3., 6., 9. …) sowie vor jedem Bild im KI-Chat.
/// Ob eine Anzeige fällig ist, entscheidet der Server; Google bestätigt sie ihm direkt (Einmal-Nonce).
/// Admins brauchen keine Anzeige und sehen zum Prüfen Googles Testanzeige im selben Takt.
@MainActor
final class AiChatAdGate {
    enum Outcome { case ready, cancelled, unavailable }

    /// Gesehen, aber noch nicht eingelöst: bleibt bis zum Erfolg erhalten, damit niemand doppelt schaut.
    private(set) var nonce: String?
    private var adminMessages = 0

    func watch(user: User) async -> Outcome {
        let fresh = UUID().uuidString
        guard await AdService.shared.prepare(for: user) else { return .unavailable }
        switch await RewardedAdPresenter().present(unitID: AdConfig.rewardedUploadID, userID: user.uid, customData: fresh) {
        case .rewarded:
            nonce = fresh
            return .ready
        case .cancelled: return .cancelled
        case .unavailable: return .unavailable
        }
    }

    func clear() { nonce = nil }

    /// Nur Vorschau: Ohne Testanzeige geht die Nachricht trotzdem raus.
    func showAdminPreview(user: User, hasImages: Bool) async {
        guard user.role == .admin else { return }
        let due = hasImages || adminMessages % 3 == 2
        if !hasImages { adminMessages += 1 }
        if due { _ = await EffectAdGate.watch(user: user) }
    }
}
