import SwiftUI
import FirebaseFunctions
import UIKit

func featureText(_ de: String, _ en: String) -> String { Locale.current.language.languageCode?.identifier == "de" ? de : en }
extension Dictionary where Key == String, Value == Any {
    func featureString(_ key: String) -> String { self[key] as? String ?? "" }
    func featureNumber(_ key: String) -> Double { (self[key] as? NSNumber)?.doubleValue ?? 0 }
    func featureRecord(_ key: String) -> [String: Any] { self[key] as? [String: Any] ?? [:] }
    func featureRows(_ key: String) -> [[String: Any]] { self[key] as? [[String: Any]] ?? [] }
    func featureBool(_ key: String) -> Bool { self[key] as? Bool == true }
}
@MainActor final class SafetyViewModel: ObservableObject {
    @Published var postal: [String: Any] = [:]
    @Published var safety: [String: Any] = [:]
    @Published var queue: [[String: Any]] = []
    @Published var settings: [String: Any] = [:]
    @Published var busy = false
    @Published var message: String?
    @Published var exportURL: URL?
    private var cursor: String?
    private var queueLoaded = false
    private var searchCollection = "shorts"
    private var searchCursor = ""
    private var searchIndexed = 0
    private let api = Functions.functions(region: "europe-west3")
    func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        let result = try await api.httpsCallable(name).call(data)
        return result.data as? [String: Any] ?? [:]
    }
    func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do { try await action() } catch { message = featureText(error.localizedDescription, "This action could not be completed. Please check the setup and try again.") }
    }
    func refresh() async { await perform { try await refreshNow() } }
    func refreshNow() async throws { postal = try await call("getPostalStatus"); safety = try await call("getSafetyStatus") }
    func request(_ data: [String: Any]) async { await perform { _ = try await call("requestPostalVerification", data); try await refreshNow() } }
    func verify(_ code: String) async { await perform { _ = try await call("verifyPostalCode", ["code": code]); try await refreshNow() } }
    func invite(_ email: String) async { await perform { _ = try await call("inviteSafetyContact", ["email": email]); try await refreshNow() } }
    func remove(_ id: String) async { await perform { _ = try await call("removeSafetyContact", ["contactId": id]); try await refreshNow() } }
    func auto(_ enabled: Bool) async { await perform { _ = try await call("saveSafetyPreferences", ["autoOptIn": enabled, "consentVersion": "safety-de-v1"]); try await refreshNow() } }
    func loadAdmin(reset: Bool = true) async { await perform {
        if reset { queue = []; cursor = nil; queueLoaded = false }
        if queueLoaded && cursor == nil { return }
        let response = try await call("getPostalAdminQueue", ["cursor": cursor ?? ""])
        queue += response.featureRows("requests").filter { item in !queue.contains { $0.featureString("id") == item.featureString("id") } }
        cursor = response["cursor"] as? String; queueLoaded = true
        settings = try await call("getPostalAdminSettings").featureRecord("settings")
    } }
    func saveIssuer(_ issuer: [String: Any], enabled: Bool) async { await perform {
        _ = try await call("savePostalAdminSettings", ["issuer": issuer, "enabled": enabled])
        settings = try await call("getPostalAdminSettings").featureRecord("settings")
        message = featureText("Versanddaten gespeichert.", "Shipping settings saved.")
    } }
    func dispatch(_ id: String, action: String, tracking: String = "") async { await perform {
        _ = try await call("updatePostalDispatch", ["requestId": id, "action": action, "trackingNumber": tracking])
        queue = try await call("getPostalAdminQueue").featureRows("requests")
    } }
    func rebuildSearch() async { await perform {
        for _ in 0..<100 {
            let result=try await call("rebuildFeedSearchIndex",["collection":searchCollection,"cursor":searchCursor]);searchIndexed += Int(result.featureNumber("indexed"))
            if result.featureBool("done") {
                message=featureText("Suchindex aufgebaut: ", "Search index built: ")+String(searchIndexed)
                searchCollection="shorts";searchCursor="";searchIndexed=0
                return
            }
            searchCollection=result.featureString("collection");searchCursor=result.featureString("cursor")
        }
        message=featureText("Teilindex aufgebaut. Bitte erneut starten.", "Partial index built. Please run again.")
    } }
    func download(_ id: String, invoiceOnly: Bool = false) async { await perform {
        let response = try await call(invoiceOnly ? "downloadPostalInvoice" : "downloadPostalPacket", ["requestId": id])
        guard let bytes = Data(base64Encoded: response.featureString("base64")) else { throw URLError(.cannotDecodeContentData) }
        let filename = response.featureString("filename").replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        exportURL = url
    } }
}
struct FeatureCard<Content: View>: View {
    let title: String
    let content: () -> Content
    init(title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline).foregroundColor(AppColor.volt); content() }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(AppColor.surfaceDark).clipShape(RoundedRectangle(cornerRadius: 18)) }
}
struct SafetyView: View {
    @StateObject private var vm = SafetyViewModel()
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @State private var email = ""
    @State private var consent = false
    var body: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 16) {
                FeatureCard(title: featureText("Dein privater Notfallpass", "Your private safety pass")) {
                    Text(featureText("Benachrichtigt bestätigte Kontakte. Kein Ersatz für 112. Unfälle können unerkannt bleiben und E-Mails verspätet eintreffen.", "Notifies confirmed contacts. Not a replacement for emergency services. Incidents can go undetected and emails can arrive late."))
                    if !vm.safety.featureBool("enabled") { Text(featureText("Noch nicht freigeschaltet. Die neue Serverversion und die Sicherheitsprüfung sind erforderlich.", "Not enabled yet. The new server version and safety review are required.")).font(.footnote).foregroundColor(AppColor.onDarkMuted) }
                    Text(vm.postal.featureBool("addressVerified") ? featureText("Postanschrift bestätigt", "Postal address confirmed") : featureText("Briefbestätigung erforderlich", "Postal verification required"))
                    NavigationLink { PostalVerificationView(vm: vm) } label: { Text(featureText("Briefbestätigung öffnen", "Open postal verification")) }
                }
                FeatureCard(title: featureText("Notfallkontakte", "Emergency contacts")) {
                    ForEach(vm.safety.featureRows("contacts"), id: \.featureIdentity) { contact in
                        Text("\(contact.featureString("email")) · \(featureStatus(contact.featureString("status")))").font(.subheadline)
                        Button(featureText("Kontakt entfernen", "Remove contact")) { Task { await vm.remove(contact.featureString("id")) } }
                    }
                    TextField(featureText("E-Mail des Kontakts", "Contact email"), text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                    Button(featureText("Einladung senden", "Send invitation")) { let value = email; email = ""; Task { await vm.invite(value) } }.disabled(vm.busy || !email.contains("@") || vm.safety.featureRows("contacts").count >= 3 || !vm.postal.featureBool("addressVerified"))
                    Text(featureText("Bis zu drei Kontakte. Meldungen erst nach deren Zustimmung; kein Konto erforderlich.", "Up to three contacts. They must accept the invitation; no account required.")).font(.footnote).foregroundColor(AppColor.onDarkMuted)
                }
                FeatureCard(title: featureText("Fahrt und Erkennung", "Ride and detection")) {
                    Text(featureText("Während einer normalen Fahrt bleibt der Standort auf deinem Gerät. Erst bei einem Alarm wird die letzte Position geteilt.", "During an ordinary ride, location stays on this device. Only an alert shares the latest position."))
                    Toggle(featureText("Standort und Sensoren für diese Fahrt aktivieren", "Enable location and sensors for this ride"), isOn: $consent)
                    Button(featureText("Fahrt starten", "Start ride")) { Task { await ride.begin(mode: .ride) } }.disabled(!consent || !canStart)
                    Button(featureText("Fahrt beenden", "Finish ride")) { Task { await ride.finish(); await vm.refresh() } }
                    Toggle(featureText("Fahrterkennung bewusst freigeben", "Explicitly enable ride learning"), isOn: Binding(get: { vm.safety.featureBool("autoOptIn") }, set: { enabled in if !enabled { ride.disableAutomatic() }; Task { await vm.auto(enabled) } })).disabled(!vm.postal.featureBool("addressVerified") || vm.busy)
                    Text(featureText("Automatischer Start erst nach mindestens drei geeigneten Lernfahrten und gesonderter Freischaltung. Erkennung ist nicht garantiert.", "Automatic start requires at least three suitable learning rides and separate enablement. Detection is not guaranteed.")).font(.footnote).foregroundColor(AppColor.onDarkMuted)
                    if vm.safety.featureBool("autoOptIn") && vm.safety.featureBool("autoDetectionEnabled") && vm.safety.featureRecord("learning").featureNumber("count") >= 3 {
                        Button(featureText("Automatische Erkennung starten", "Start automatic detection")) { Task { await ride.begin(mode: .automatic) } }.disabled(!consent || !canStart)
                    }
                    if !ride.status.isEmpty { Text(ride.status).font(.subheadline).foregroundColor(AppColor.volt) }
                }
                Button { Task { await ride.begin(mode: .alert) } } label: { Text(featureText("SOS – 60-Sekunden-Alarm starten", "SOS – Start 60-second countdown")).font(.headline).frame(maxWidth: .infinity).padding(16).background(AppColor.volt).foregroundColor(AppColor.backgroundDark).clipShape(RoundedRectangle(cornerRadius: 14)) }.disabled(!canStart)
                if ride.hasAlert || !vm.safety.featureRecord("incident").isEmpty {
                    Button(featureText("Mir geht’s gut / Freigabe beenden", "I am safe / Stop sharing")) { Task { await ride.cancelAlert(); if !vm.safety.featureRecord("incident").isEmpty { await vm.perform { _ = try await vm.call("stopSafetyAlert", ["incidentId": vm.safety.featureRecord("incident").featureString("id")]); try await vm.refreshNow() } } } }
                }
                NavigationLink { MobilityMapView() } label: { FeatureCard(title: featureText("Tankstellen & Ladepunkte", "Fuel & charging map")) { Text(featureText("Passend zum ausgewählten Garagenfahrzeug", "For your selected garage vehicle")) } }.buttonStyle(.plain)
                Button(featureText("Status aktualisieren", "Refresh status")) { Task { await vm.refresh() } }
                if vm.busy { ProgressView().tint(AppColor.volt) }
            }.padding(20) }
            .background(AppColor.backgroundDark).foregroundColor(AppColor.onDark).navigationTitle("SOS").task { await vm.refresh() }.toast($vm.message, isError: true)
        }
    }
    private var canStart: Bool { vm.safety.featureBool("enabled") && vm.postal.featureBool("addressVerified") && vm.safety.featureRows("contacts").contains { $0.featureString("status") == "CONFIRMED" } }
}
extension Dictionary where Key == String, Value == Any { var featureIdentity: String { featureString("id") } }
struct PostalVerificationView: View {
    @ObservedObject var vm: SafetyViewModel
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var street = ""
    @State private var postcode = ""
    @State private var city = ""
    @State private var code = ""
    @State private var guardianEmail = ""
    @State private var accepted = false
    @State private var showExport = false
    private var request: [String: Any] { vm.postal.featureRecord("request") }
    private var newRequest: Bool { request.isEmpty || ["VERIFIED","CANCELLED"].contains(request.featureString("status")) || (request.featureNumber("expiresAt") > 0 && request.featureNumber("expiresAt") < Date().timeIntervalSince1970 * 1000) }
    var body: some View {
        Form {
            if vm.postal.featureBool("guardianRequired") && !vm.postal.featureBool("guardianApproved") {
                Section(featureText("Freigabe durch Sorgeberechtigte", "Guardian consent")) {
                    Text(featureText("Bei Konten unter 16 Jahren oder ohne Altersangabe ist zuerst die Zustimmung einer volljährigen sorgeberechtigten Person erforderlich. Die normale App bleibt nutzbar.", "For accounts under 16 or without age information, an adult legal guardian must consent first. The ordinary app remains available."))
                    TextField(featureText("E-Mail der sorgeberechtigten Person", "Legal guardian email"),text:$guardianEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    Button(featureText("Zustimmung anfragen", "Request consent")) { Task { await vm.perform { _=try await vm.call("inviteSafetyGuardian",["email":guardianEmail]);vm.message=featureText("Einladung versandt. Nach Bestätigung bitte aktualisieren.", "Invitation sent. Refresh after it is accepted.") } } }.disabled(vm.busy || !guardianEmail.contains("@"))
                    Button(featureText("Status aktualisieren", "Refresh status")) { Task { await vm.refresh() } }
                }
            } else {
            if let url=URL(string:vm.postal.featureString("termsUrl")),url.scheme=="https" { Link(featureText("Versand- und Nutzungsbedingungen", "Shipping and service terms"),destination:url) }
            if let url=URL(string:vm.postal.featureString("privacyUrl")),url.scheme=="https" { Link(featureText("Datenschutz", "Privacy"),destination:url) }
            if !request.isEmpty { Section(featureText("Dein Bestätigungsbrief", "Your verification letter")) {
                Text(featureStatus(request.featureString("status"))); Text(request.featureString("invoiceNumber"))
                Button(featureText("Rechnung herunterladen", "Download invoice")) { Task { await vm.download(request.featureString("id"), invoiceOnly: true) } }.disabled(vm.busy)
                Text(featureText("Bitte vor dem Versand überweisen. Der Admin bestätigt den Zahlungseingang.", "Please pay before dispatch. The admin confirms received payment.")).font(.footnote)
                if !request.featureString("trackingNumber").isEmpty { Text(request.featureString("trackingNumber")) }
                if request.featureNumber("inputAvailableAt") > 0 { Text(featureText("Codeeingabe ab: ", "Code entry from: ") + Date(timeIntervalSince1970: request.featureNumber("inputAvailableAt")/1000).formatted()) }
                if request.featureString("status") == "SENT" {
                    TextField(featureText("Achtstelliger Briefcode", "Eight-digit letter code"), text: $code).keyboardType(.numberPad)
                    Button(featureText("Postanschrift bestätigen", "Confirm postal address")) { Task { await vm.verify(code) } }.disabled(vm.busy || code.count != 8 || Date().timeIntervalSince1970 * 1000 < request.featureNumber("inputAvailableAt"))
                }
            } }
            if newRequest { Section(featureText("Brief anfordern", "Request a letter")) {
                Text(featureText("Deine Adresse bleibt privat. Der Brief bestätigt den Postzugriff, nicht deine amtliche Identität.", "Your address stays private. The letter confirms postal access, not your official identity."))
                TextField(featureText("Vorname", "First name"), text: $firstName).textContentType(.givenName)
                TextField(featureText("Nachname", "Last name"), text: $lastName).textContentType(.familyName)
                TextField(featureText("Straße und Hausnummer", "Street and house number"), text: $street).textContentType(.streetAddressLine1)
                TextField(featureText("Postleitzahl", "Postal code"), text: $postcode).textContentType(.postalCode).keyboardType(.numberPad)
                TextField(featureText("Stadt", "City"), text: $city).textContentType(.addressCity)
                Text(featureText("Versand nur Deutschland. Standardbriefporto: ", "Germany only. Standard postage: ") + String(format: "%.2f €", vm.postal.featureRecord("quote").featureNumber("amountCents") / 100))
                Toggle(featureText("Ich bestelle den kostenpflichtigen Brief. Die Rechnung wird beigelegt.", "I order the paid letter. The invoice will be enclosed."), isOn: $accepted)
                Button(featureText("Zahlungspflichtig bestellen", "Place paid order")) { Task { await vm.request(["firstName": firstName,"lastName":lastName,"street":street,"postcode":postcode,"city":city,"acceptPostalTerms":accepted,"expectedAmountCents":vm.postal.featureRecord("quote").featureNumber("amountCents")]) } }.disabled(vm.busy || !accepted || firstName.isEmpty || lastName.isEmpty || street.isEmpty || postcode.count != 5 || city.isEmpty || !vm.postal.featureBool("configured"))
            } }
            }
        }.navigationTitle(featureText("Briefbestätigung", "Postal verification")).toast($vm.message, isError: true)
        .onChange(of: vm.exportURL) { value in if value != nil { showExport = true } }
        .sheet(isPresented: $showExport, onDismiss: { if let url=vm.exportURL { try? FileManager.default.removeItem(at:url) };vm.exportURL=nil }) { if let url=vm.exportURL { PostalPDFShare(url:url) } }
        .onAppear { let address = request.featureRecord("address"); firstName = address.featureString("firstName"); lastName = address.featureString("lastName"); street = address.featureString("street"); postcode = address.featureString("postcode"); city = address.featureString("city") }
    }
}
struct PostalAdminView: View {
    @StateObject private var vm = SafetyViewModel()
    @State private var showSettings = false
    @State private var showExport = false
    @State private var printing: String?
    var body: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 16) {
            Text(featureText("Nur Admin · Brief und Rechnung gemeinsam herunterladen. Den tatsächlichen Druck danach ausdrücklich bestätigen.", "Admin only · Download letter and invoice together. Explicitly confirm actual printing afterwards.")).foregroundColor(AppColor.onDarkMuted)
            Button(featureText("Absender und Rechnungsdaten", "Sender and invoice settings")) { showSettings.toggle() }
            if showSettings { PostalIssuerEditor(vm: vm) }
            SafetyAdminPanels(vm:vm)
            ForEach(vm.queue, id: \.featureIdentity) { item in PostalQueueCard(item: item, vm: vm, printing: $printing) }
            if vm.queue.isEmpty && !vm.busy { Text(featureText("Keine Versandaufträge.", "No shipping orders.")) }
            if vm.busy { ProgressView().tint(AppColor.volt) }
            Button(featureText("Weitere Aufträge laden", "Load more orders")) { Task { await vm.loadAdmin(reset: false) } }.disabled(vm.busy)
        }.padding(20) }.background(AppColor.backgroundDark).foregroundColor(AppColor.onDark).navigationTitle(featureText("Versand & Rechnungen", "Shipping & invoices"))
        .task { await vm.loadAdmin() }.toast($vm.message, isError: true)
        .onChange(of: vm.exportURL) { value in if value != nil { showExport = true } }
        .sheet(isPresented: $showExport, onDismiss: { if let url = vm.exportURL { try? FileManager.default.removeItem(at: url) }; vm.exportURL = nil }) { if let url = vm.exportURL { PostalPDFShare(url: url) } }
        .confirmationDialog(featureText("Beide Seiten wirklich gedruckt?", "Have both pages actually been printed?"), isPresented: Binding(get: { printing != nil }, set: { if !$0 { printing = nil } })) {
            Button(featureText("Druck bestätigen – 24-Stunden-Frist starten", "Confirm printing – start 24-hour period")) { if let id = printing { Task { await vm.dispatch(id, action: "printed") } }; printing = nil }
        } message: { Text(featureText("Die Rechnung muss dem Brief beigelegt werden.", "The invoice must be enclosed with the letter.")) }
    }
}
private struct PostalQueueCard: View {
    let item: [String: Any]
    @ObservedObject var vm: SafetyViewModel
    @Binding var printing: String?
    @State private var tracking = ""
    var body: some View {
        FeatureCard(title: item.featureString("invoiceNumber")) {
            let address = item.featureRecord("address")
            Text("\(address.featureString("firstName")) \(address.featureString("lastName"))\n\(address.featureString("street"))\n\(address.featureString("postcode")) \(address.featureString("city"))")
            Text("\(featureStatus(item.featureString("status"))) · \(featureStatus(item.featureString("paymentStatus")))").font(.caption)
            Button(featureText("Rechnung herunterladen", "Download invoice")) { Task { await vm.download(item.featureString("id"),invoiceOnly:true) } }.disabled(vm.busy)
            if item.featureString("paymentStatus")=="PAID" && ["REQUESTED","PRINTED","SENT"].contains(item.featureString("status")) { Button(featureText("Brief + Rechnung als PDF", "Letter + invoice PDF")) { Task { await vm.download(item.featureString("id")) } }.disabled(vm.busy) }
            if item.featureString("status") == "REQUESTED" && item.featureString("paymentStatus")=="PAID" { Button(featureText("Druck bestätigen", "Confirm printing")) { printing = item.featureString("id") } }
            if item.featureString("status") == "PRINTED" {
                TextField(featureText("Matrixcode-Sendungsnummer", "Matrix-code tracking number"), text: $tracking).textFieldStyle(.roundedBorder)
                Button(featureText("Versand bestätigen", "Confirm dispatch")) { Task { await vm.dispatch(item.featureString("id"), action: "sent", tracking: tracking) } }.disabled(vm.busy || tracking.replacingOccurrences(of: " ", with: "").count < 10)
            }
            if ["REQUESTED","PRINTED"].contains(item.featureString("status")) { Button(featureText("Auftrag ablehnen / stornieren", "Reject / cancel order"),role:.destructive) { Task { await vm.dispatch(item.featureString("id"),action:"cancel") } }.disabled(vm.busy) }
            if item.featureString("paymentStatus")=="REFUND_DUE" { Button(featureText("Tatsächliche Rückzahlung bestätigen", "Confirm actual refund")) { Task { await vm.dispatch(item.featureString("id"),action:"refunded") } }.disabled(vm.busy) }
            if item.featureString("paymentStatus") != "PAID" && item.featureString("status") != "CANCELLED" { Button(featureText("Zahlungseingang bestätigen", "Confirm received payment")) { Task { await vm.dispatch(item.featureString("id"), action: "paid") } }.disabled(vm.busy) }
        }.onAppear { tracking = item.featureString("trackingNumber") }
    }
}
private struct PostalIssuerEditor: View {
    @ObservedObject var vm: SafetyViewModel
    @State private var name = ""
    @State private var street = ""
    @State private var postcode = ""
    @State private var city = ""
    @State private var tax = ""
    @State private var iban = ""
    @State private var vat = "0"
    @State private var taxNote = ""
    @State private var enabled = false
    var body: some View {
        FeatureCard(title: featureText("Rechnungssteller", "Invoice issuer")) {
            Group {
                TextField(featureText("Vollständiger Name / Firma", "Legal name / company"), text: $name)
                TextField(featureText("Straße und Hausnummer", "Street and house number"), text: $street)
                TextField(featureText("Postleitzahl", "Postal code"), text: $postcode)
                TextField(featureText("Stadt", "City"), text: $city)
                TextField(featureText("Steuernummer / USt-ID", "Tax number / VAT ID"), text: $tax)
                TextField("IBAN", text: $iban)
                TextField(featureText("Umsatzsteuer: 0 oder 19", "VAT percent: 0 or 19"), text: $vat).keyboardType(.numberPad)
                TextField(featureText("Steuerhinweis (bei 0 % erforderlich)", "Tax exemption note (required for 0%)"), text: $taxNote)
            }.textFieldStyle(.roundedBorder)
            Toggle(featureText("Briefbestellungen freischalten", "Enable letter orders"), isOn: $enabled)
            Button(featureText("Speichern", "Save")) { Task { await vm.saveIssuer(["name":name,"street":street,"postcode":postcode,"city":city,"taxNumber":tax,"iban":iban,"vatPercent":Int(vat) ?? -1,"taxNote":taxNote], enabled: enabled) } }.disabled(vm.busy)
        }.onAppear { let data = vm.settings.featureRecord("issuer"); name = data.featureString("name"); street = data.featureString("street"); postcode = data.featureString("postcode"); city = data.featureString("city"); tax = data.featureString("taxNumber"); iban = data.featureString("iban"); vat = String(Int(data.featureNumber("vatPercent"))); taxNote = data.featureString("taxNote"); enabled = vm.settings.featureBool("enabled") }
    }
}
private struct PostalPDFShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

func featureStatus(_ value:String)->String {
    switch value {
    case "REQUESTED": return featureText("Brief angefordert","Letter requested")
    case "PRINTED": return featureText("Gedruckt","Printed")
    case "SENT": return featureText("Versandt","Sent")
    case "VERIFIED": return featureText("Anschrift bestätigt","Address confirmed")
    case "CANCELLED": return featureText("Storniert","Cancelled")
    case "INVITED": return featureText("Einladung offen","Invitation pending")
    case "CONFIRMED": return featureText("Kontakt bestätigt","Contact confirmed")
    case "REVOKED": return featureText("Zugang widerrufen","Access revoked")
    case "REFUND_DUE": return featureText("Erstattung ausstehend","Refund pending")
    case "REFUNDED": return featureText("Erstattet","Refunded")
    case "PAID": return featureText("Bezahlt","Paid")
    case "OPEN": return featureText("Zahlung offen","Payment pending")
    case "PENDING": return featureText("Prüfung offen","Review pending")
    case "APPROVED": return featureText("Freigeschaltet","Approved")
    default: return value
    }
}
