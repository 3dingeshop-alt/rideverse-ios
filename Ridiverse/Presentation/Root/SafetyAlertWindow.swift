import SwiftUI
import UIKit

/// SOS-/Sturz-Countdown und empfangene Alarme in einem eigenen Fenster über allem.
/// Als normales Vollbild erscheinen sie nicht, solange ein anderes Blatt offen ist (Kommentare, Kamera …) –
/// dann fehlt der große Abbrechen-Knopf.
@MainActor
final class SafetyAlertWindow {
    static let shared = SafetyAlertWindow()
    private var window: UIWindow?

    func update(visible: Bool) {
        guard visible else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil else { return }
        // Auch gesperrt oder im Hintergrund: Beim Entsperren soll der Alarm schon da sein.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        scene.windows.forEach { $0.endEditing(true) }
        let next = UIWindow(windowScene: scene)
        next.windowLevel = .alert + 1
        next.rootViewController = UIHostingController(rootView: SafetyAlertContent().rideverseAppearance())
        next.isHidden = false
        window = next
    }
}

private struct SafetyAlertContent: View {
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @ObservedObject private var received = ReceivedSafetyRouter.shared

    var body: some View {
        if let endsAt = ride.countdownEndsAt {
            SosCountdownOverlay(endsAt: endsAt, isFall: ride.countdownIsFall) { Task { await ride.cancelAlert() } }
        } else if let id = received.incidentId {
            ReceivedSafetyAlertView(incidentId: id) { received.incidentId = nil }.id(id)
        }
    }
}
