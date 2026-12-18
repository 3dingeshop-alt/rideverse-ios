import SwiftUI

/// SOS einrichten auf einer Seite: Name → Kontakt verknüpfen → Benachrichtigungen.
/// Neue Kontakte entstehen nur noch per App; bestehende E-Mail-Kontakte bleiben gültig und sind als auslaufend markiert.
struct SafetySetupView: View {
    @ObservedObject var vm: SafetyViewModel
    @EnvironmentObject private var auth: AuthViewModel
    @State private var first = ""
    @State private var last = ""
    @State private var guardianEmail = ""
    @State private var showCode = false
    @State private var showFriends = false

    private var contacts: [[String: Any]] { vm.safety.featureRows("contacts") }
    private var nameSaved: Bool { vm.safety.featureBool("profileReady") }
    private var confirmed: Bool { contacts.contains { $0.featureString("status") == "CONFIRMED" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                if nameSaved && confirmed {
                    Label(featureText("SOS ist eingerichtet.", "SOS is set up."), systemImage: "checkmark.seal.fill")
                        .font(.headline).foregroundColor(AppColor.success)
                }
                nameCard
                contactsCard
                alertsCard
                NavigationLink { SafetyContactInboxView() } label: {
                    Label(featureText("Selbst Notfallkontakt sein / Code eingeben", "Be a contact yourself / enter code"), systemImage: "person.crop.circle.badge.checkmark")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                OfflineSOSCard()
                legalLinks(vm.postal)
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("SOS einrichten", "Set up SOS")).navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: prefill)
        .refreshable { await vm.refresh() }
        .sheet(isPresented: $showCode, onDismiss: { Task { await vm.refresh() } }) { SafetyContactCodeView(vm: vm) }
        .sheet(isPresented: $showFriends) { SafetyFriendPickerView(vm: vm) }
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

    private var nameCard: some View {
        FeatureCard(title: featureText("1. Dein Name", "1. Your name")) {
            if vm.safety.featureBool("guardianRequired") && !vm.safety.featureBool("guardianApproved") {
                Text(featureText("Für den Notfallbereich ist zuerst die Zustimmung einer sorgeberechtigten Person nötig.", "A legal guardian must approve the safety feature first."))
                TextField(featureText("E-Mail der sorgeberechtigten Person", "Guardian email"), text: $guardianEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                Button(featureText("Zustimmung anfragen", "Request consent")) {
                    Task { await vm.perform { _ = try await vm.call("inviteSafetyGuardian", ["email": guardianEmail]); vm.message = featureText("Einladung gesendet.", "Invitation sent.") } }
                }.disabled(vm.busy || !guardianEmail.contains("@"))
            } else {
                Text(featureText("Damit deine Kontakte wissen, von wem das SOS kommt.", "So your contacts know who sent the SOS.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                TextField(featureText("Vorname", "First name"), text: $first).textContentType(.givenName).textFieldStyle(.roundedBorder)
                TextField(featureText("Nachname", "Last name"), text: $last).textContentType(.familyName).textFieldStyle(.roundedBorder)
                if first != vm.safety.featureString("firstName") || last != vm.safety.featureString("lastName") || !nameSaved {
                    Button(featureText("Name speichern", "Save name")) {
                        Task { await vm.perform { _ = try await vm.call("saveSafetyPass", ["firstName": first, "lastName": last]); try await vm.refreshNow() } }
                    }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || first.trimmingCharacters(in: .whitespaces).isEmpty || last.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private var contactsCard: some View {
        FeatureCard(title: featureText("2. Deine Notfallkontakte", "2. Your emergency contacts")) {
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
            if nameSaved {
                Button { showFriends = true } label: { Label(featureText("Freund auswählen", "Choose a friend"), systemImage: "person.badge.plus") }.buttonStyle(SafetyPrimaryStyle())
                Button { showCode = true } label: { Label(featureText("QR-Code oder Code zeigen", "Show QR code or code"), systemImage: "qrcode").frame(maxWidth: .infinity, minHeight: 44) }
                Text(featureText("Die Person braucht RideVerse und tippt auf „Annehmen“. Fertig.", "The person needs RideVerse and taps “Accept”. Done."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            } else {
                Text(featureText("Speichere zuerst deinen Namen.", "Save your name first.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
    }

    private func statusText(_ contact: [String: Any]) -> String {
        contact.featureString("status") == "CONFIRMED" ? featureText("Bestätigt", "Confirmed") : featureText("Wartet auf Annahme", "Waiting for acceptance")
    }

    private var alertsCard: some View {
        FeatureCard(title: featureText("3. Benachrichtigungen", "3. Notifications")) {
            NavigationLink { SafetyPermissionsView() } label: { Label(featureText("Berechtigungen prüfen", "Check permissions"), systemImage: "checkmark.shield").frame(minHeight: 40) }
            Toggle(featureText("SOS meiner Kontakte darf bei mir klingeln", "Let my contacts' SOS ring on my phone"), isOn: Binding(
                get: { vm.safety.featureBool("receiveEmergencyAlarms") },
                set: { value in Task { await vm.perform { _ = try await vm.call("saveEmergencyAlertPreference", ["enabled": value]); try await vm.refreshNow() } } }))
                .disabled(vm.busy).tint(AppColor.accent)
            PushReadinessView()
        }
    }
}
