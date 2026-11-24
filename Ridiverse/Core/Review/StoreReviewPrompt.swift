import UIKit
import StoreKit

/// Bewertungsabfrage des Systems (App Store). Apple entscheidet am Ende selbst, ob der Dialog erscheint (höchstens dreimal im Jahr), und meldet
/// nicht zurück, ob bewertet wurde. Deshalb fragen wir selten und nur nach echter Nutzung: mindestens 4 App-Starts, 3 Tage seit dem ersten
/// Start und 90 Tage seit der letzten Anfrage, nach 45 Sekunden im Vordergrund und nie während einer Fahrt. Spiegel zu Android `PlayReviewPrompt`.
enum StoreReviewPrompt {
    private static let minStarts = 4
    private static let minDaysSinceFirstStart = 3.0
    private static let minDaysBetweenRequests = 90.0
    private static var counted = false

    /// Zählt höchstens einmal je App-Start (auch wenn die Ansicht mehrmals erscheint).
    @MainActor static func countStartOnce(defaults: UserDefaults = .standard) {
        guard !counted else { return }
        counted = true
        defaults.set(defaults.integer(forKey: "review_starts") + 1, forKey: "review_starts")
        if defaults.object(forKey: "review_first_start") == nil { defaults.set(Date().timeIntervalSince1970, forKey: "review_first_start") }
    }

    static func isDue(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let first = defaults.object(forKey: "review_first_start") as? Double ?? now.timeIntervalSince1970
        let last = defaults.double(forKey: "review_last_request")
        let day = 86_400.0
        return defaults.integer(forKey: "review_starts") >= minStarts
            && now.timeIntervalSince1970 - first >= minDaysSinceFirstStart * day
            && (last == 0 || now.timeIntervalSince1970 - last >= minDaysBetweenRequests * day)
    }

    /// Wartet 45 Sekunden (die Aufgabe endet, wenn die Ansicht verschwindet) und zeigt den Dialog, falls fällig.
    @MainActor static func requestIfDue(isRiding: () -> Bool) async {
        countStartOnce()
        guard isDue() else { return }
        do { try await Task.sleep(nanoseconds: 45_000_000_000) } catch { return }
        guard isDue(), !isRiding(), UIApplication.shared.applicationState == .active,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
        // Vor dem Anzeigen merken: Apple zählt die Anfrage ebenfalls gegen sein Kontingent.
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "review_last_request")
        SKStoreReviewController.requestReview(in: scene)
    }
}
