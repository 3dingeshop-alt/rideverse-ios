import SwiftUI

/// Sturzerkennung in „SOS einrichten“: Schalter, was dafür noch fehlt, woran die App einen Sturz erkennt und der Sturztest.
struct FallDetectionCard: View {
    @ObservedObject var vm: SafetyViewModel
    let locationGranted: Bool
    let backgroundGranted: Bool
    let contactReady: Bool
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @AppStorage(AppSwitches.sosKey) private var sosOn = true
    @AppStorage(AppSwitches.locationKey) private var locationOn = true

    private struct Condition: Identifiable {
        let title: String
        let met: Bool
        var id: String { title }
    }

    private var on: Bool { vm.safety.featureBool("fallDetectionOptIn") }
    /// Der Server gibt die Erkennung frei; ohne Freigabe hilft auch der eigene Schalter nicht.
    private var released: Bool { vm.safety.featureBool("fallDetectionEnabled") }

    private var conditions: [Condition] {
        var rows = [
            Condition(title: featureText("Bewegungssensor", "Motion sensor"), met: ride.motionAvailable),
            Condition(title: featureText("SOS eingeschaltet und zugestimmt", "SOS on and consent given"), met: sosOn && vm.safety.featureBool("consentAccepted")),
            Condition(title: featureText("Ein bestätigter Notfallkontakt", "A confirmed emergency contact"), met: contactReady),
            Condition(title: featureText("Standort eingeschaltet und erlaubt", "Location on and allowed"), met: locationOn && locationGranted),
            Condition(title: featureText("Standort „Immer“ für gesperrtes Handy", "Location “Always” for a locked phone"), met: backgroundGranted)
        ]
        if on { rows.append(Condition(title: featureText("Von RideVerse freigeschaltet", "Enabled by RideVerse"), met: released)) }
        return rows
    }

    private var ready: Bool { on && conditions.allSatisfy(\.met) }

    var body: some View {
        FeatureCard(title: featureText("Sturzerkennung", "Fall detection")) {
            Toggle(featureText("Stürze erkennen", "Detect falls"), isOn: Binding(get: { on }, set: { value in Task { await vm.fallDetection(value) } }))
                .tint(AppColor.accent)
                .disabled(vm.busy || !vm.safety.featureBool("profileReady") || !ride.motionAvailable)
            Text(featureText("Mit dem Einschalten erlaubst du ausdrücklich, mögliche Sturzhinweise und im Alarmfall deine letzte Position an deine bestätigten Kontakte weiterzugeben.",
                             "By turning this on you explicitly allow possible fall indications and, in an alert, your latest location to be shared with your confirmed contacts."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)

            Label(ready ? featureText("Bereit, sobald du eine Fahrt startest", "Ready as soon as you start a ride")
                        : (on ? featureText("Es fehlt noch etwas", "Something is missing") : featureText("Ausgeschaltet", "Turned off")),
                  systemImage: ready ? "checkmark.seal.fill" : (on ? "exclamationmark.triangle.fill" : "power"))
                .font(.subheadline.weight(.semibold))
                .foregroundColor(ready ? AppColor.success : (on ? AppColor.warning : AppColor.textSecondary))
            ForEach(conditions) { condition in
                HStack(spacing: RVSpacing.s) {
                    Image(systemName: condition.met ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(condition.met ? AppColor.success : AppColor.warning)
                    Text(condition.title).font(.footnote).foregroundColor(condition.met ? AppColor.textSecondary : AppColor.textPrimary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(condition.met ? featureText("erfüllt", "met") : featureText("fehlt", "missing"))
            }

            RVDivider()
            Text(featureText("So erkennt die App einen Sturz", "How the app recognises a fall")).font(.subheadline.weight(.semibold))
            rule(1, featureText("Du fährst seit mindestens 20 Sekunden.", "You have been riding for at least 20 seconds."))
            rule(2, featureText("Es gibt einen harten Aufprall.", "There is a hard impact."))
            rule(3, featureText("Du stehst innerhalb von 6 Sekunden.", "You stop within 6 seconds."))
            rule(4, featureText("Das Handy liegt danach 8 Sekunden ruhig.", "The phone then lies still for 8 seconds."))
            Text(featureText("Dann läuft ein Countdown von 30 Sekunden. Mit „Mir geht’s gut“ brichst du ab.", "Then a 30 second countdown runs. Tap “I am safe” to cancel."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)

            NavigationLink { FallTestView() } label: {
                Label(featureText("Sturztest machen", "Try the fall test"), systemImage: "iphone.gen3.radiowaves.left.and.right")
                    .font(.headline).foregroundColor(AppColor.textPrimary).frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
            .buttonStyle(RVPressStyle())
            Text(featureText("Die Erkennung kann Stürze übersehen oder Fehlalarme auslösen.", "Detection can miss falls or raise false alarms."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }

    private func rule(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RVSpacing.s) {
            Text("\(number)").font(.caption.weight(.heavy)).foregroundColor(AppColor.accent).frame(width: 16)
            Text(text).font(.footnote).foregroundColor(AppColor.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Eigene Seite für den Sturztest, damit die Sensoren nur dort laufen.
struct FallTestView: View {
    @ObservedObject private var ride = RideSafetyMonitor.shared

    var body: some View {
        ScrollView { FallTestCard(rideActive: ride.rideActive).padding(RVSpacing.xl) }
            .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Sturztest", "Fall test")).navigationBarTitleDisplayMode(.inline)
    }
}
