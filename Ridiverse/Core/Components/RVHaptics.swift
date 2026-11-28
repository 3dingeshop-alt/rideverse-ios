import UIKit

/// Zentrale, sparsame Haptik (Gegenstück zu Android `core/ui/components`).
/// Nur für einmalige Ereignisse verwenden (gesendet, veröffentlicht), nie für Dauerereignisse.
enum RVHaptic {
    /// Leichter Impuls, z. B. nach erfolgreich gesendeter Chat-Nachricht.
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Erfolgsimpuls, z. B. wenn ein Upload abgeschlossen veröffentlicht wurde.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
