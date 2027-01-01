import Foundation

/// Ist das Tageskontingent verbraucht, schaltet ein Werbevideo eine weitere Antwort frei. Ob es gilt, prüft der Server.
@MainActor
enum AiExtraByAd {
    /// Werbung blockiert nie: Ohne Video geht die Anfrage mit leerem Wert („versucht“) raus.
    static func run<T>(user: User, _ request: (String) async throws -> T) async throws -> T? {
        let gate = AiChatAdGate()
        let ready: Bool
        if case .ready = await gate.watch(user: user) { ready = true } else { ready = false }
        let nonce = ready ? (gate.nonce ?? "") : ""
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
