import Foundation

/// Jeder Wechsel zu einer Profil-Animation kostet ein kurzes Werbevideo (Entscheidung des Inhabers, 25.12.2026).
/// Frei bleiben „Keine“ und die gerade getragene Animation. Reine Logik, geprüft in `Tests/EffectAdPolicyChecks.swift`.
enum EffectAdPolicy {
    static func needsAd(_ effect: String, active: String) -> Bool { !effect.isEmpty && effect != active }
}
