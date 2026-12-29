import SwiftUI

/// Probealarm: derselbe Ablauf wie ein echtes SOS, aber nur auf diesem iPhone. Es gibt hier keinen Serveraufruf.
struct SafetyDrillView: View {
    let safety: [String: Any]
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase: Phase = .ready
    @State private var countdown: Task<Void, Never>?

    private enum Phase: Equatable { case ready, running(Date), cancelled, finished }
    private static let seconds: TimeInterval = 60

    private var confirmedContacts: Int { safety.featureRows("contacts").filter { $0.featureString("status") == "CONFIRMED" }.count }
    private var canStartReal: Bool { OfflineSOS.shared.canStartOffline || SOSButton.ready(safety) }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.xl) {
                Text(featureText("PROBE – es wird nichts gesendet", "PRACTICE – nothing is sent"))
                    .font(.headline.weight(.heavy)).foregroundColor(AppColor.onGold)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, RVSpacing.m)
                    .background(AppColor.gold, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                switch phase {
                case .ready: ready
                case .running(let endsAt): running(endsAt)
                case .cancelled:
                    result(icon: "checkmark.circle.fill", title: featureText("Abgebrochen", "Cancelled"),
                           text: featureText("Genauso brichst du ein echtes SOS ab. Vor Ablauf der Zeit erfährt dann niemand davon.", "This is exactly how you cancel a real SOS. Before the time runs out, nobody is told."))
                case .finished:
                    result(icon: "bell.fill", title: featureText("Jetzt würde es ernst", "This is when it gets real"), text: finishedText)
                }
            }
            .padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Probealarm", "Practice alarm")).navigationBarTitleDisplayMode(.inline)
        .onDisappear { stop() }
        .onChange(of: scenePhase) { value in if value == .background, case .running = phase { stop(); phase = .ready } }
        // Ein echter Alarm oder ein erkannter Sturz hat immer Vorrang.
        .onChange(of: ride.hasAlert) { active in if active { stop(); dismiss() } }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: RVSpacing.l) {
            Text(featureText("Erlebe einmal in Ruhe, was beim SOS passiert: 60 Sekunden Countdown, Alarmton und der große Knopf zum Abbrechen.",
                             "See what happens during an SOS without stress: a 60 second countdown, the alarm sound and the big cancel button."))
            Label(contactsText, systemImage: confirmedContacts > 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundColor(confirmedContacts > 0 ? AppColor.success : AppColor.warning)
            Label(featureText("Achtung, der Alarmton ist laut.", "Careful, the alarm sound is loud."), systemImage: "speaker.wave.3.fill")
                .foregroundColor(AppColor.textSecondary)
            Button(featureText("Probe starten", "Start practice")) { start() }.buttonStyle(SafetyPrimaryStyle())
        }
        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func running(_ endsAt: Date) -> some View {
        VStack(spacing: RVSpacing.l) {
            Text(featureText("Bei einem echten SOS würden deine Notfallkontakte benachrichtigt in", "In a real SOS your emergency contacts would be notified in"))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                Text("\(Int(ceil(max(0, endsAt.timeIntervalSince(context.date)))))")
                    .font(.system(.largeTitle, design: .rounded).weight(.black)).scaleEffect(2).monospacedDigit().frame(height: 120)
            }
            Button(featureText("ABBRECHEN · Mir geht’s gut", "CANCEL · I am safe")) { stop(); phase = .cancelled }.buttonStyle(SafetyPrimaryStyle())
            if canStartReal {
                Button(featureText("Ich brauche wirklich Hilfe: echtes SOS starten", "I really need help: start a real SOS")) {
                    stop()
                    Task { await ride.begin(mode: .alert) }
                }
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error).frame(maxWidth: .infinity, minHeight: 52)
            }
        }
    }

    private func result(icon: String, title: String, text: String) -> some View {
        VStack(spacing: RVSpacing.l) {
            Image(systemName: icon).font(.largeTitle).foregroundColor(AppColor.accent).accessibilityHidden(true)
            Text(title).font(.title2.weight(.heavy))
            Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary)
            Text(featureText("Das war nur eine Probe. Es wurde nichts gesendet.", "This was only practice. Nothing was sent.")).font(.subheadline.weight(.semibold))
            Button(featureText("Noch einmal", "Try again")) { phase = .ready }.buttonStyle(SafetyPrimaryStyle())
        }
        .multilineTextAlignment(.center)
    }

    private var contactsText: String {
        switch confirmedContacts {
        case 0: return featureText("Du hast noch keinen bestätigten Notfallkontakt. Ein echtes SOS erreicht so niemanden.", "You have no confirmed emergency contact yet. A real SOS would reach nobody.")
        case 1: return featureText("1 Notfallkontakt hat bestätigt.", "1 emergency contact has confirmed.")
        default: return featureText("\(confirmedContacts) Notfallkontakte haben bestätigt.", "\(confirmedContacts) emergency contacts have confirmed.")
        }
    }

    private var finishedText: String {
        confirmedContacts == 0
            ? featureText("Du hast noch keinen bestätigten Kontakt. Richte zuerst einen unter „SOS einrichten“ ein.", "You have no confirmed contact yet. Add one first under “Set up SOS”.")
            : featureText("Bei einem echten SOS bekommen deine bestätigten Kontakte jetzt eine Nachricht mit deinem Standort, sofern Handy und Server Verbindung haben.", "In a real SOS your confirmed contacts would now get a message with your location, provided the phone and the server have a connection.")
    }

    private func start() {
        guard !ride.hasAlert else { return }
        let endsAt = Date().addingTimeInterval(Self.seconds)
        phase = .running(endsAt)
        CountdownAudio.shared.start(key: "drill", seconds: Self.seconds)
        countdown = Task {
            do { try await Task.sleep(nanoseconds: UInt64(Self.seconds * 1_000_000_000)) } catch { return }
            stop()
            phase = .finished
        }
    }

    private func stop() {
        countdown?.cancel(); countdown = nil
        CountdownAudio.shared.stop(key: "drill")
    }
}
