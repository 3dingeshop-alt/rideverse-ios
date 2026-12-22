import SwiftUI

/// SOS einrichten auf einer Seite: Zustimmen → Kontakt verknüpfen → Benachrichtigungen. Der Name ist freiwillig.
/// Neue Kontakte entstehen nur noch per App; bestehende E-Mail-Kontakte bleiben gültig und sind als auslaufend markiert.
struct SafetySetupView: View {
    @ObservedObject var vm: SafetyViewModel
    @EnvironmentObject private var auth: AuthViewModel
    @State private var first = ""
    @State private var last = ""
    @State private var guardianEmail = ""
    @State private var showCode = false
    @State private var showFriends = false
    @State private var agreed = false
    @State private var showScanner = false
    @AppStorage(AppSwitches.sosKey) private var sosOn = true
    @AppStorage(AppSwitches.locationKey) private var locationOn = true

    private var contacts: [[String: Any]] { vm.safety.featureRows("contacts") }
    private var ready: Bool { vm.safety.featureBool("profileReady") }
    private var consented: Bool { vm.safety.featureBool("consentAccepted") }
    private var confirmed: Bool { contacts.contains { $0.featureString("status") == "CONFIRMED" } }

    @AppStorage("rideverse.sos.askedAllPermissions") private var askedPermissions = false
    @StateObject private var permissions = SafetyPermissionSetup()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                if ready && consented && confirmed {
                    Label(featureText("SOS ist eingerichtet.", "SOS is set up."), systemImage: "checkmark.seal.fill")
                        .font(.headline).foregroundColor(AppColor.success)
                }
                switchesCard
                consentCard
                contactsCard
                alertsCard
                nameCard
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
        .task {
            // Einmal je Gerät: alle Berechtigungen gleich beim Einrichten abfragen.
            guard !askedPermissions else { return }
            askedPermissions = true
            await permissions.requestAll()
        }
        .refreshable { await vm.refresh() }
        .sheet(isPresented: $showCode, onDismiss: { Task { await vm.refresh() } }) { SafetyContactCodeView(vm: vm) }
        .sheet(isPresented: $showFriends) { SafetyFriendPickerView(vm: vm) }
        .sheet(isPresented: $showScanner) {
            QRScannerSheet(hint: featureText("Code der anderen Person scannen", "Scan the other person's code")) { value in
                if let code = URLComponents(string: value)?.queryItems?.first(where: { $0.name == "code" })?.value { SafetyContactRouter.shared.open(code: code) }
                else { vm.message = featureText("Das ist kein RideVerse-Kontaktcode.", "This is not a RideVerse contact code.") }
            }
        }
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

    private var consentCard: some View {
        FeatureCard(title: featureText("1. Zustimmen", "1. Agree")) {
            if consented {
                Label(featureText("Du hast zugestimmt. Ein Tipp auf SOS löst sofort aus.", "You agreed. One tap on SOS triggers immediately."), systemImage: "checkmark.circle.fill")
                    .font(.footnote).foregroundColor(AppColor.success)
            } else {
                Text(featureText("Ich willige ausdrücklich ein, dass RideVerse meine Sicherheitsmeldung, mögliche Sturzhinweise, meinen Namen und die letzte Position für bis zu 120 Minuten an meine bestätigten Kontakte weitergibt. Ich kann die Freigabe beenden.",
                                 "I explicitly consent to RideVerse sharing my safety alert, possible fall indication, name and latest location with my confirmed contacts for up to 120 minutes. I can stop sharing."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                Toggle(featureText("Ich bin einverstanden", "I agree"), isOn: $agreed).tint(AppColor.accent)
                Button(featureText("Weiter", "Continue")) { Task { await accept() } }.buttonStyle(SafetyPrimaryStyle()).disabled(!agreed || vm.busy)
            }
        }
    }

    /// Zustimmung speichern; das Klingeln bei SOS der Kontakte und das SOS ohne Empfang sind damit gleich an.
    private func accept() async {
        await vm.perform {
            _ = try await vm.call("saveSafetyPreferences", ["consentVersion": "safety-de-v2"])
            _ = try await vm.call("saveEmergencyAlertPreference", ["enabled": true])
            try await vm.refreshNow()
        }
        if OfflineSOS.shared.enabled { await OfflineSOS.shared.setSending(true) }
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

    private var nameCard: some View {
        FeatureCard(title: featureText("Dein Name (freiwillig)", "Your name (optional)")) {
            if vm.safety.featureBool("guardianRequired") && !vm.safety.featureBool("guardianApproved") {
                Text(featureText("Für den Notfallbereich ist zuerst die Zustimmung einer sorgeberechtigten Person nötig.", "A legal guardian must approve the safety feature first."))
                TextField(featureText("E-Mail der sorgeberechtigten Person", "Guardian email"), text: $guardianEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                Button(featureText("Zustimmung anfragen", "Request consent")) {
                    Task { await vm.perform { _ = try await vm.call("inviteSafetyGuardian", ["email": guardianEmail]); vm.message = featureText("Einladung gesendet.", "Invitation sent.") } }
                }.disabled(vm.busy || !guardianEmail.contains("@"))
            } else {
                Text(featureText("Ohne Angabe sehen deine Kontakte deinen Anzeigenamen.", "Without it your contacts see your display name.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                TextField(featureText("Vorname", "First name"), text: $first).textContentType(.givenName).textFieldStyle(.roundedBorder)
                TextField(featureText("Nachname", "Last name"), text: $last).textContentType(.familyName).textFieldStyle(.roundedBorder)
                if first != vm.safety.featureString("firstName") || last != vm.safety.featureString("lastName") {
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
            if ready && consented {
                Button { showScanner = true } label: { Label(featureText("QR-Code der anderen Person scannen", "Scan their QR code"), systemImage: "qrcode.viewfinder") }.buttonStyle(SafetyPrimaryStyle())
                Button { showFriends = true } label: { Label(featureText("Freund auswählen", "Choose a friend"), systemImage: "person.badge.plus").frame(maxWidth: .infinity, minHeight: 44) }
                Button { showCode = true } label: { Label(featureText("Meinen QR-Code zeigen", "Show my QR code"), systemImage: "qrcode").frame(maxWidth: .infinity, minHeight: 44) }
                Text(featureText("Die Person braucht RideVerse und tippt auf „Annehmen“. Dann seid ihr gegenseitig Notfallkontakt.", "The person needs RideVerse and taps “Accept”. Then you are each other's contact."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            } else {
                Text(featureText("Stimme zuerst oben zu.", "Agree above first.")).font(.footnote).foregroundColor(AppColor.textSecondary)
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
