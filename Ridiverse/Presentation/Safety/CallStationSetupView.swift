import SwiftUI
import FirebaseFunctions

@MainActor private final class CallStationSetupModel: ObservableObject {
    @Published var state: [String: Any] = [:]
    @Published var busy = false
    @Published var message: String?
    @Published var credential = ""
    @Published var loaded = false
    private let api = Functions.functions(region: "europe-west3")
    init() { Task { await refresh() } }
    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await api.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }
    func refresh(clearMessage: Bool = true) async {
        if clearMessage { message = nil }
        defer { loaded = true }
        do { state = try await call("getSafetyCallSetup") }
        catch { message = [message, featureText("Status konnte nicht aktualisiert werden: ", "Could not refresh status: ") + error.localizedDescription].compactMap { $0 }.joined(separator: "\n") }
    }
    func perform(_ name: String, _ data: [String: Any] = [:]) async {
        guard !busy else { return }; busy = true; message = nil; defer { busy = false }
        do {
            let result = try await call(name, data)
            if name == "issueSafetyCallStation" { credential = result.featureString("credential") }
            if name == "setSafetyCallContactPhone" { message = result.featureBool("confirmed") ? featureText("Nummer gespeichert. Anrufe sind bestätigt.", "Number saved. Calls are confirmed.") : featureText("Nummer gespeichert. Die Anruf-Zustimmung steht noch aus.", "Number saved. Call consent is still pending.") }
            if name == "requestSafetyVoiceConsent" { message = featureText("Bestätigungsmail gesendet. Der Kontakt muss seine Nummer und die Anrufe ausdrücklich bestätigen.", "Confirmation email sent. The contact must explicitly confirm their number and calls.") }
            await refresh(clearMessage: false)
        } catch { message = error.localizedDescription }
    }
}

struct CallStationSetupView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var model = CallStationSetupModel()
    @State private var confirmPairing = false
    var body: some View {
        Group {
            if model.state.featureBool("allowed") {
                FeatureCard(title: featureText("Private Anrufstation", "Private call station"), beta: true) {
                    Text(featureText("Freigegeben für: ", "Enabled for: ") + model.state.featureString("accountEmail")).font(.caption)
                    Text(featureText("1. Telefonnummer speichern und vom Kontakt per E-Mail bestätigen lassen. 2. Stationszugang erzeugen und auf deinem Oukitel eintragen. 3. Auf dem Oukitel die SIM auswählen. 4. Hier und auf dem Oukitel Anrufe einschalten.", "1. Save a number and have the contact confirm it by email. 2. Generate station access and enter it on your Oukitel. 3. Select a SIM on the Oukitel. 4. Enable calls here and on the Oukitel.")).font(.footnote)
                    Text(featureText("Nach einem SOS und abgelaufenem Countdown wird der bestätigte Kontakt angerufen. Derzeit ohne gesprochene Audioansage. Anrufe können Kosten verursachen.", "After an SOS countdown expires, the confirmed contact is called. Currently without a spoken audio announcement. Calls may incur charges.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    ForEach(model.state.featureRows("contacts"), id: \.featureIdentity) { contact in
                        CallStationContactRow(contact: contact, busy: model.busy) { name, data in
                            Task { await model.perform(name, data) }
                        }
                    }
                    if model.state.featureRows("contacts").isEmpty {
                        Text(featureText("Füge zuerst oben einen Notfallkontakt hinzu und lasse ihn die Einladung bestätigen.", "Add an emergency contact above first and have them accept the invitation.")).font(.footnote)
                    }
                    Button(featureText("Stationszugang erzeugen / ersetzen", "Generate / replace station access")) { confirmPairing = true }.disabled(model.busy)
                    if !model.credential.isEmpty {
                        Text(featureText("Nur auf deinem Oukitel eintragen. Wird nur jetzt angezeigt.", "Enter only on your Oukitel. Shown only now.")).font(.caption)
                        Text(model.credential).font(.caption.monospaced()).textSelection(.enabled).privacySensitive()
                        Button(featureText("Stationszugang kopieren", "Copy station access")) { UIPasteboard.general.string = model.credential }
                    }
                    Text(model.state.featureBool("stationPaired") ? featureText("Stationszugang vorhanden", "Station access exists") : featureText("Noch keine Station gekoppelt", "No station paired yet")).font(.caption)
                    if model.state.featureNumber("stationLastSeenAt") > 0 {
                        Text(featureText("Station zuletzt erreicht: ", "Station last reached: ") + Date(timeIntervalSince1970: model.state.featureNumber("stationLastSeenAt") / 1000).formatted()).font(.caption)
                    }
                    Toggle(featureText("Anruf-Aufträge für mein Konto aktivieren", "Enable call jobs for my account"), isOn: Binding(get: { model.state.featureBool("liveCallingEnabled") }, set: { value in Task { await model.perform("setSafetyCallStationEnabled", ["enabled": value]) } })).disabled(model.busy).tint(AppColor.accent)
                    Button(featureText("Status aktualisieren", "Refresh status")) { Task { await model.refresh() } }.disabled(model.busy)
                    if model.busy { ProgressView() }
                    if let message = model.message { Text(message).font(.footnote) }
                }
            } else if auth.currentUser?.email.lowercased() == "s60560925@gmail.com" {
                FeatureCard(title: featureText("Private Anrufstation", "Private call station"), beta: true) {
                    Text(featureText("Angemeldet als: ", "Signed in as: ") + (auth.currentUser?.email ?? "")).font(.caption)
                    if !model.loaded {
                        ProgressView(featureText("Freigabe wird geladen …", "Loading access …"))
                    } else {
                        Text(model.message ?? featureText("Für dieses angemeldete Konto wurde keine Einrichtungsfreigabe zurückgegeben.", "No setup access was returned for this signed-in account.")).font(.footnote)
                        Button(featureText("Freigabe erneut laden", "Reload access")) { Task { await model.refresh() } }
                    }
                }
            }
        }
        .onDisappear { model.credential = "" }
        .confirmationDialog(featureText("Neuen Stationszugang erstellen? Ein bisheriger Zugang wird ungültig und Anrufe werden ausgeschaltet.", "Create new station access? Previous access becomes invalid and calls are switched off."), isPresented: $confirmPairing, titleVisibility: .visible) {
            Button(featureText("Zugang erstellen", "Create access")) { Task { await model.perform("issueSafetyCallStation") } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
    }
}

private struct CallStationContactRow: View {
    let contact: [String: Any]
    let busy: Bool
    let action: (String, [String: Any]) -> Void
    @State private var phone = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(contact.featureString("email")).font(.subheadline.weight(.semibold))
            if contact.featureString("status") == "CONFIRMED" {
                TextField(featureText("Telefonnummer mit +49 …", "Phone number with country code …"), text: $phone).keyboardType(.phonePad).textFieldStyle(.roundedBorder)
                Text(featureText("Keine Notrufnummern wie 112. Nur die private Nummer dieser Person.", "No emergency numbers such as 112. Only this person's private number.")).font(.caption)
                Button(featureText("Nummer speichern", "Save number")) { action("setSafetyCallContactPhone", ["contactId": contact.featureString("id"), "phone": phone]) }.disabled(busy || phone.isEmpty)
                Text(contact.featureString("phone").isEmpty ? featureText("Noch keine Telefonnummer gespeichert", "No phone number saved yet") : featureText("Gespeichert: ", "Saved: ") + contact.featureString("phone")).font(.caption).privacySensitive()
                Text(contact.featureBool("confirmed") ? featureText("Anrufen ausdrücklich erlaubt", "Calls explicitly allowed") : featureText("Anruf-Zustimmung noch offen", "Call consent pending")).font(.caption).foregroundColor(AppColor.textSecondary)
                Button(featureText("Bestätigungsmail senden", "Send confirmation email")) { action("requestSafetyVoiceConsent", ["contactId": contact.featureString("id")]) }.disabled(busy || contact.featureString("phone").isEmpty)
            } else {
                Text(featureText("Zuerst die normale Notfallkontakt-Einladung bestätigen lassen.", "Have the regular emergency contact invitation accepted first.")).font(.caption)
            }
        }
        .onAppear { phone = contact.featureString("phone") }
        .onChange(of: contact.featureString("phone")) { phone = $0 }
    }
}
