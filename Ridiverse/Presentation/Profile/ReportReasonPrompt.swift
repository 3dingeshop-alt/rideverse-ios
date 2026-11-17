import UIKit

@MainActor enum ReportReasonPrompt {
    static func ask() async -> String? {
        try? await Task.sleep(nanoseconds:350_000_000)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top, !(top is UIAlertController) else { return nil }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title:featureText("Inhalt melden", "Report content"),message:featureText("Was ist daran problematisch? Bitte beschreibe den Grund kurz.", "What is the problem? Please briefly explain the reason."),preferredStyle:.alert)
            alert.addTextField { field in field.placeholder = featureText("Begründung (mindestens 5 Zeichen)", "Reason (at least 5 characters)") }
            let submit = UIAlertAction(title:featureText("Melden", "Report"),style:.default) { _ in continuation.resume(returning:String((alert.textFields?.first?.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).prefix(300))) }
            submit.isEnabled = false
            alert.textFields?.first?.addAction(UIAction { [weak alert, weak submit] _ in submit?.isEnabled = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).count >= 5 },for:.editingChanged)
            alert.addAction(UIAlertAction(title:featureText("Abbrechen", "Cancel"),style:.cancel) { _ in continuation.resume(returning:nil) })
            alert.addAction(submit); top.present(alert,animated:true)
        }
    }
}
