import Foundation

/// Welche Profil-Animationen ein kurzes Video brauchen und wie lange die Freischaltung gilt. Reine Logik, geprüft in
/// `Tests/EffectAdPolicyChecks.swift`. Reiner Schmuck, deshalb merkt sich das nur das Gerät; der Server kennt keine Sperre.
enum EffectAdPolicy {
    /// Kennungen wie in `AvatarEffect`. Alle anderen bleiben immer frei.
    static let special: Set<String> = ["polar", "comet", "tacho", "lightning"]
    static let unlockDays = 7
    private static let day: TimeInterval = 86_400

    static func unlockEnd(from now: Date) -> Date { now.addingTimeInterval(Double(unlockDays) * day) }

    /// Eine bereits getragene Animation bleibt, auch wenn die Freischaltung abgelaufen ist.
    static func needsAd(_ effect: String, active: String, unlockedUntil: Date?, now: Date) -> Bool {
        guard special.contains(effect), effect != active else { return false }
        guard let unlockedUntil else { return true }
        return unlockedUntil <= now
    }
}
