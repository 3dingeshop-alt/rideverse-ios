import Foundation

/// Ist das Tageskontingent verbraucht, schaltet ein Werbevideo eine weitere Antwort frei. Ob es gilt, prüft der Server.
@MainActor
enum AiExtraByAd {
    /// `nil`, wenn das Video abgebrochen wurde.
    static func run<T>(user: User, _ request: (String) async throws -> T) async throws -> T? {
        let gate = AiChatAdGate()
        switch await gate.watch(user: user) {
        case .cancelled: return nil
        case .unavailable:
            throw AiApiError(reason: "NO_AD", text: featureText("Gerade ist kein Werbevideo verfügbar. Bitte versuche es gleich noch einmal.", "No ad is available right now. Please try again in a moment."), resetAt: nil)
        case .ready: break
        }
        let nonce = gate.nonce ?? ""
        var waits = 0
        while true {
            do {
                return try await request(nonce)
            } catch let failure as AiApiError where failure.reason == "AD_REWARD_PENDING" && waits < 9 {
                // Googles Bestätigung kann nach dem Video einige Sekunden brauchen.
                waits += 1
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    static var title: String { featureText("Mit Werbevideo noch einmal", "Once more with a video ad") }
}
