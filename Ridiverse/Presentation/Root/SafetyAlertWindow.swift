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
        } else if let record = ride.resumable {
            SosNoticeOverlay(icon: "cross.case.fill", title: featureText("SOS war aktiv", "SOS was active"),
                             text: resumeText(record),
                             primary: featureText("SOS fortsetzen", "Continue SOS"), primaryAction: { Task { await ride.resumeAlert() } },
                             secondary: featureText("Mir geht’s gut · Beenden", "I am safe · End"), secondaryAction: { Task { await ride.cancelAlert() } })
        } else if let notice = ride.notice {
            switch notice {
            case .blocked(let reason):
                SosNoticeOverlay(icon: "exclamationmark.triangle.fill", title: featureText("SOS wurde NICHT gesendet", "SOS was NOT sent"),
                                 text: reason + "\n\n" + featureText("Deine Kontakte wissen nichts davon. Bei Gefahr 112 rufen.", "Your contacts have not been told. Call emergency services if in danger."),
                                 primary: featureText("Verstanden", "Got it"), primaryAction: { ride.notice = nil })
            case .stopUnconfirmed:
                SosNoticeOverlay(icon: "wifi.exclamationmark", title: featureText("SOS hier beendet", "SOS ended here"),
                                 text: RideSafetyMonitor.stopUnconfirmedText,
                                 primary: featureText("Verstanden", "Got it"), primaryAction: { ride.notice = nil })
            }
        } else if let id = received.incidentId {
            ReceivedSafetyAlertView(incidentId: id) { received.incidentId = nil }.id(id)
        }
    }

    private func resumeText(_ record: SOSActiveRecord) -> String {
        let time = record.startedAt.formatted(date: .omitted, time: .shortened)
        return record.incidentId == nil
            ? featureText("Die App wurde beendet, während dein SOS von \(time) Uhr lief. Der Server hatte es noch nicht bestätigt. Beim Fortsetzen werden deine Kontakte sofort benachrichtigt, wenn der Countdown schon vorbei ist.",
                          "The app closed while your SOS from \(time) was running. The server had not confirmed it yet. If you continue, your contacts are notified right away once the countdown has passed.")
            : featureText("Die App wurde beendet, während dein SOS von \(time) Uhr lief. Beim Server ist es angekommen. Fortsetzen sendet deinen Standort weiter.",
                          "The app closed while your SOS from \(time) was running. The server has received it. Continuing keeps sending your location.")
    }
}
