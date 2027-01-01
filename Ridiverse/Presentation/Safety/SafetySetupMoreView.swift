import SwiftUI

/// Alles, was man zum Einrichten von SOS nicht braucht: Schalter, Kontakte verwalten, Name, Klingeln, SOS ohne Empfang.
struct SafetySetupMoreView: View {
    @ObservedObject var vm: SafetyViewModel
    @EnvironmentObject private var auth: AuthViewModel
    @State private var first = ""
    @State private var last = ""
    @AppStorage(AppSwitches.sosKey) private var sosOn = true
    @AppStorage(AppSwitches.locationKey) private var locationOn = true

    private var contacts: [[String: Any]] { vm.safety.featureRows("contacts") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                if !contacts.isEmpty { contactsCard }
                alertsCard
                if vm.safety.featureBool("profileReady") { nameCard }
                OfflineSOSCard()
                switchesCard
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("SOS-Einstellungen", "SOS settings")).navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: prefill)
        .refreshable { await vm.refresh() }
        .toast($vm.message)
    }

    /// Name aus dem gespeicherten Notfallpass, sonst aus dem Anzeigenamen vorschlagen.
    private func prefill() {
        first = vm.safety.featureString("firstName")
        last = vm.safety.featureString("lastName")
        guard first.isEmpty && last.isEmpty else { return }
        let parts = (auth.currentUser?.displayName ?? "").split(separator: " ").map(String.init)
        if parts.count >= 2 { first = parts.dropLast().joined(separator: " "); last = parts.last ?? "" }
    }

    /// Hauptschalter dieses Geräts: SOS-Funktion und Standort ganz ausschalten (21.12.2026).
    private var switchesCard: some View {
        FeatureCard(title: featureText("Funktionen", "Features")) {
            Toggle(featureText("SOS-Funktion verwenden", "Use the SOS function"), isOn: $sosOn).tint(AppColor.accent)
                .onChange(of: sosOn) { on in if !on { RideSafetyMonitor.shared.disableAutomatic() } }
            Toggle(featureText("Standort beim Fahren teilen", "Share location while riding"), isOn: $locationOn).tint(AppColor.accent)
                .onChange(of: locationOn) { on in if !on { RideSafetyMonitor.shared.disableAutomatic() } }
            Text(featureText("Ausgeschaltet starten SOS, Fahrt- und Sturzerkennung nicht. Ohne Standort entfallen Fahrterkennung und Live-Teilen mit anderen; Karte, Tankstellen und Umkreissuche funktionieren weiter. Ein ausgelöstes SOS bleibt möglich.",
                             "When off, SOS, ride and fall detection do not start. Without location, ride detection and live sharing with others are off; map, fuel stations and nearby search keep working. A triggered SOS still works."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
        }
    }

    private var removesName: Bool { first.trimmingCharacters(in: .whitespaces).isEmpty && last.trimmingCharacters(in: .whitespaces).isEmpty }

    private var nameCard: some View {
        FeatureCard(title: featureText("Dein Name (freiwillig)", "Your name (optional)")) {
            Text(featureText("Ohne Angabe sehen deine Kontakte deinen Anzeigenamen.", "Without it your contacts see your display name.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            TextField(featureText("Vorname", "First name"), text: $first).textContentType(.givenName).textFieldStyle(.roundedBorder)
            TextField(featureText("Nachname", "Last name"), text: $last).textContentType(.familyName).textFieldStyle(.roundedBorder)
            if first != vm.safety.featureString("firstName") || last != vm.safety.featureString("lastName") {
                Button(removesName ? featureText("Name entfernen", "Remove name") : featureText("Name speichern", "Save name")) {
                    Task { await vm.perform { _ = try await vm.call("saveSafetyPass", ["firstName": first, "lastName": last]); try await vm.refreshNow() } }
                }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || first.trimmingCharacters(in: .whitespaces).isEmpty != last.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var contactsCard: some View {
        FeatureCard(title: featureText("Deine Notfallkontakte", "Your emergency contacts")) {
            ForEach(contacts, id: \.featureIdentity) { contact in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: RVSpacing.xs) {
                        Text(contact.featureString("email"))
                        Text(statusText(contact)).font(.caption).foregroundColor(AppColor.textSecondary)
                        if contact.featureBool("app") && contact.featureString("status") == "CONFIRMED" && !contact.featureBool("pushReady") {
                            Text(featureText("Auf dem Handy dieser Person sind Benachrichtigungen noch nicht bereit.", "Notifications are not ready on this person's phone yet."))
                                .font(.caption).foregroundColor(AppColor.warning)
                        }
                        if !contact.featureBool("app") {
                            Text(featureText("E-Mail-Kontakt – läuft bald aus. Verknüpfe die Person per App.", "Email contact – ending soon. Link this person through the app."))
                                .font(.caption).foregroundColor(AppColor.warning)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) { Task { await vm.remove(contact.featureString("id")) } } label: { Image(systemName: "trash").padding(RVSpacing.s) }
                        .accessibilityLabel(featureText("Kontakt entfernen", "Remove contact"))
                }
            }
        }
    }

    private func statusText(_ contact: [String: Any]) -> String {
        contact.featureString("status") == "CONFIRMED" ? featureText("Bestätigt", "Confirmed") : featureText("Wartet auf Annahme", "Waiting for acceptance")
    }

    private var alertsCard: some View {
        FeatureCard(title: featureText("Benachrichtigungen", "Notifications")) {
            NavigationLink { SafetyPermissionsView() } label: { Label(featureText("Berechtigungen prüfen", "Check permissions"), systemImage: "checkmark.shield").frame(minHeight: 40) }
            Toggle(featureText("SOS meiner Kontakte darf bei mir klingeln", "Let my contacts' SOS ring on my phone"), isOn: Binding(
                get: { vm.safety.featureBool("receiveEmergencyAlarms") },
                set: { value in Task { await vm.perform { _ = try await vm.call("saveEmergencyAlertPreference", ["enabled": value]); try await vm.refreshNow() } } }))
                .disabled(vm.busy).tint(AppColor.accent)
            PushReadinessView()
        }
    }
}
