import SwiftUI
import FirebaseFunctions
import UIKit

/// Zweisprachige Texte: Der deutsche Text dient als Schlüssel in `Localizable.strings`. Gibt es
/// dort eine Übersetzung für die aktuelle Sprache, wird sie verwendet; sonst Deutsch bzw. Englisch.
func featureText(_ de: String, _ en: String) -> String {
    if Locale.current.language.languageCode?.identifier == "de" { return de }
    let translated = NSLocalizedString(de, comment: "")
    return translated != de ? translated : en
}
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
    init() {
        // Zuletzt bekannte SOS-Einstellungen sofort anzeigen – auch offline, bevor der Server antwortet.
        if let cached = SafetyStatusCache.load() { safety = cached; postal = cached }
    }
    func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        let result = try await api.httpsCallable(name).call(data)
        return result.data as? [String: Any] ?? [:]
    }
    func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do { try await action() } catch { message = featureText(error.localizedDescription, "This action could not be completed. Please check the setup and try again.") }
    }
    func refresh() async { await perform { try await refreshNow() } }
    func refreshNow() async throws { safety = try await call("getSafetyStatus"); postal = safety; SafetyStatusCache.save(safety); OfflineSOS.shared.rememberEligibility(safety); RideSafetyMonitor.shared.setFallDetection(safety.featureBool("fallDetectionEnabled"), optIn: safety.featureBool("fallDetectionOptIn")) }
    func request(_ data: [String: Any]) async { await perform { _ = try await call("requestPostalVerification", data); try await refreshNow(); message = featureText("Dein kostenloser Brief ist angefragt.", "Your free letter has been requested.") } }
    func verify(_ code: String) async { await perform { _ = try await call("verifyPostalCode", ["code": code]); try await refreshNow() } }
    func invite(_ email: String) async { await perform { _ = try await call("inviteSafetyContact", ["email": email]); try await refreshNow() } }
    func remove(_ id: String) async { await perform { _ = try await call("removeSafetyContact", ["contactId": id]); try await refreshNow() } }
    func auto(_ enabled: Bool) async { await perform { _ = try await call("saveSafetyPreferences", ["autoOptIn": enabled, "consentVersion": "safety-de-v2"]); try await refreshNow() } }
    func fallDetection(_ enabled: Bool) async { await perform {
        if !enabled { RideSafetyMonitor.shared.setFallDetection(false) }
        _ = try await call("saveSafetyPreferences", ["fallDetectionOptIn":enabled, "consentVersion":"safety-de-v2"])
        try await refreshNow()
        RideSafetyMonitor.shared.setFallDetection(safety.featureBool("fallDetectionEnabled"), optIn: safety.featureBool("fallDetectionOptIn"))
    } }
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
        let response = try await call("getPostalAdminQueue"); queue = response.featureRows("requests"); cursor = response["cursor"] as? String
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
    var beta: Bool
    let content: () -> Content
    init(title: String, beta: Bool = false, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.beta = beta; self.content = content }
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.m) { HStack(spacing:RVSpacing.s) {Text(title).font(.headline).foregroundColor(AppColor.textPrimary);if beta {BetaBadge()}}; content() }
            .frame(maxWidth:.infinity,alignment:.leading)
            .rvCard()
    }
}
struct SafetyPrimaryStyle: ButtonStyle {
    var danger = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.headline).frame(maxWidth:.infinity,minHeight:52)
            .foregroundColor(danger ? .white : AppColor.onBrand)
            .background(danger ? AppColor.error : AppColor.pulse,in:RoundedRectangle(cornerRadius:RVRadius.m+2,style:.continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}
private struct SafetyMenuRow: View {
    let icon:String
    let title:String
    let subtitle:String
    var body:some View {
        HStack(spacing:14) {
            Image(systemName:icon).font(.title3).foregroundColor(AppColor.accent).frame(width:42,height:46)
            VStack(alignment:.leading,spacing:4) { HStack {Text(title).font(.headline).foregroundColor(AppColor.textPrimary);if ["exclamationmark.triangle","person.2","figure.outdoor.cycle"].contains(icon) {BetaBadge()}};Text(subtitle).font(.caption).foregroundColor(AppColor.textSecondary) }
            Spacer(minLength:8);Image(systemName:"chevron.right").font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
        }.padding(14).background(AppColor.surface,in:RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous)).overlay(RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous).stroke(AppColor.separator,lineWidth:0.5))
    }
}
struct SafetyView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var vm = SafetyViewModel()
    @ObservedObject private var ride = RideSafetyMonitor.shared
    var body:some View {
        NavigationStack {
            ScrollView { VStack(alignment:.leading,spacing:22) {
                if !vm.safety.featureRecord("incident").isEmpty {
                    NavigationLink {SafetyRideView(vm:vm)} label:{Label(featureText("Aktive Sicherheitsmeldung öffnen","Open active safety alert"),systemImage:"exclamationmark.circle").font(.headline).foregroundColor(AppColor.error).frame(maxWidth:.infinity,alignment:.leading).padding(16).background(AppColor.surface,in:RoundedRectangle(cornerRadius:16))}.buttonStyle(.plain)
                }
                // SOS-Startseite: ein großer Auslöser, darunter „Einrichten“. Fahrt, Freunde-Karte, Meldungen und Karte liegen im ☰-Menü des Profils.
                RideStatusCard()
                SafetySOSCard(vm:vm)
                NavigationLink { SafetyPermissionsView() } label: { Label(featureText("Berechtigungen vor der Fahrt prüfen", "Check permissions before riding"),systemImage:"checkmark.shield").font(.subheadline) }
                // Direkter Fahrtstart ohne Umweg über das Menü; nur wenn die Einwilligung schon gespeichert ist, sonst über „Fahrt & Sicherheit“.
                if vm.safety.featureBool("consentAccepted") && vm.safety.featureBool("enabled") && vm.safety.featureBool("profileReady") && vm.safety.featureRows("contacts").contains(where:{$0.featureString("status")=="CONFIRMED"}) && vm.safety.featureRecord("incident").isEmpty && !ride.rideActive {
                    Button(featureText("Fahrt starten","Start ride")) { Task {await RideSafetyMonitor.shared.begin(mode:.ride)} }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy)
                }
                NavigationLink { SafetyPassView(vm:vm) } label: { Text(featureText("Einrichten","Set up")).font(.headline).frame(maxWidth:.infinity,minHeight:52).foregroundColor(AppColor.onBrand).background(AppColor.pulse,in:RoundedRectangle(cornerRadius:RVRadius.m+2,style:.continuous)) }.buttonStyle(.plain)
                if auth.currentUser?.email.lowercased() == "s60560925@gmail.com" {
                    NavigationLink {
                        ScrollView { CallStationSetupView().padding(20) }.background(RVBackdrop())
                            .navigationTitle(featureText("Private Anrufstation", "Private call station")).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        RVListRow(icon: "phone.connection", title: featureText("Private Anrufstation", "Private call station"), subtitle: featureText("Oukitel koppeln und Anrufnummern einrichten", "Pair Oukitel and set up call numbers"))
                    }.buttonStyle(.plain)
                }
                // Unterwegs-Bereiche liegen hier beim SOS (nicht mehr im Profilmenü).
                VStack(spacing: 0) {
                    RVSectionHeader(title: featureText("Unterwegs", "On the road"))
                    RVGroup {
                        NavigationLink { SafetyRideView(vm: vm) } label: {
                            RVListRow(icon: "figure.outdoor.cycle", title: featureText("Fahrt & Sturzerkennung", "Ride & fall detection"), subtitle: featureText("Fahrt starten, Sturzerkennung, Sturztest", "Start a ride, fall detection, fall test"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { RideLogView() } label: {
                            RVListRow(icon: "chart.xyaxis.line", title: featureText("Meine Fahrten", "My rides"), subtitle: featureText("Strecke, Dauer und Geschwindigkeit", "Distance, duration and speed"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { FriendsMapView() } label: {
                            RVListRow(icon: "person.2", title: featureText("Freunde-Karte", "Friends map"), subtitle: featureText("Standort zeitlich begrenzt mit Freunden teilen", "Share your location with friends for a limited time"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { HazardsView() } label: {
                            RVListRow(icon: "exclamationmark.triangle", title: featureText("Meldungen", "Reports"), subtitle: featureText("Gefahren und Hindernisse – nur im Stand", "Hazards and obstacles – only while stationary"), badge: "Beta")
                        }.buttonStyle(.plain)
                        RVDivider()
                        NavigationLink { MobilityMapView() } label: {
                            RVListRow(icon: "fuelpump", title: featureText("In deiner Nähe", "Nearby"), subtitle: featureText("Tankstellen und Ladestationen", "Fuel and charging stations"))
                        }.buttonStyle(.plain)
                        RVDivider()
                        RVListRow(icon: "location.north", title: featureText("Navigation", "Navigation"), subtitle: featureText("Routenplanung kommt bald", "Route planning is coming soon"))
                    }
                }
                Text(featureText("Kein Ersatz für 112. Erkennung und E-Mail-Zustellung sind nicht garantiert.","Not a replacement for emergency services. Detection and email delivery are not guaranteed.")).font(.caption).foregroundColor(AppColor.textSecondary)
                legalLinks(vm.postal)
            }.padding(20) }.background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Fahrt & Sicherheit","Ride & safety")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.navigationBarTrailing) { Button { Task { await vm.refresh() } } label: { Image(systemName:"arrow.clockwise") }.disabled(vm.busy) } }
            .task {await vm.refresh();while !Task.isCancelled {try? await Task.sleep(nanoseconds:5_000_000_000);if !vm.safety.featureRecord("incident").isEmpty {await vm.refresh()}}}.refreshable { await vm.refresh() }.toast($vm.message)

        }
    }
}

private struct SafetySOSCard:View {
    @ObservedObject var vm:SafetyViewModel
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @ObservedObject private var relay = OfflineSOS.shared
    @State private var confirmConsent=false
    /// Antippen statt Halten: SOS erst nach ausdrücklicher Bestätigung.
    @State private var confirmSos=false
    private func startSos() { if vm.safety.featureBool("consentAccepted") || relay.canStartOffline {Task {await ride.begin(mode:.alert)}} else {confirmConsent=true} }
    private func cancelSos() { Task { await ride.cancelAlert(); if !vm.safety.featureRecord("incident").isEmpty { await vm.perform { _=try await vm.call("stopSafetyAlert",["incidentId":vm.safety.featureRecord("incident").featureString("id")]);try await vm.refreshNow() } } } }
    var body:some View {
VStack(spacing:14) {
                    if ride.hasAlert || !vm.safety.featureRecord("incident").isEmpty {
                        SafetyIncidentStatus(incident:vm.safety.featureRecord("incident"),serverNow:vm.safety.featureNumber("serverNow"))
                        CaretakerStatusView(incident:vm.safety.featureRecord("incident"))
                        Button(featureText("Mir geht’s gut · Beenden","I am safe · Stop sharing")) { cancelSos() }.buttonStyle(SafetyPrimaryStyle())
                    } else {
                        SosHoldButton(enabled:canStart, onTrigger:{ startSos() }, onTapToConfirm:{ confirmSos=true })
                        if !canStart { Text(setupHint).font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center) }
                    }
                }
            .confirmationDialog(featureText("SOS jetzt auslösen?","Trigger SOS now?"),isPresented:$confirmSos,titleVisibility:.visible) {
                Button(featureText("SOS auslösen","Trigger SOS"),role:.destructive) { startSos() }
                Button(featureText("Abbrechen","Cancel"),role:.cancel) {}
            } message: { Text(featureText("Es startet ein Countdown von 60 Sekunden. Danach werden deine bestätigten Notfallkontakte per E-Mail und, falls verfügbar, in ihrer App alarmiert.","A 60-second countdown starts. Afterwards your confirmed emergency contacts are alerted by email and, where available, in their app.")) }
            .confirmationDialog(featureText("Private Sicherheitsmeldung erlauben?","Allow private safety alerts?"),isPresented:$confirmConsent,titleVisibility:.visible) {
                Button(featureText("Einwilligen und SOS starten","Consent and start SOS")) {Task {await vm.perform {_=try await vm.call("saveSafetyPreferences",["autoOptIn":vm.safety.featureBool("autoOptIn"),"consentVersion":"safety-de-v2"]);try await vm.refreshNow();await ride.begin(mode:.alert)}}}
                Button(featureText("Abbrechen","Cancel"),role:.cancel) {}
            } message: {Text(featureText("Ich willige ausdrücklich ein, dass RideVerse meine Sicherheitsmeldung, mögliche Sturzhinweise, meinen Namen und die letzte Position für bis zu 120 Minuten an meine bestätigten Kontakte weitergibt. Ich kann die Freigabe beenden.","I explicitly consent to RideVerse sharing my safety alert, possible fall indication, name and latest location with my confirmed contacts for up to 120 minutes. I can stop sharing."))}
    }
    private var canStart:Bool { relay.canStartOffline || (vm.safety.featureBool("enabled") && vm.safety.featureBool("profileReady") && vm.safety.featureRows("contacts").contains { $0.featureString("status")=="CONFIRMED" }) }
    private var setupHint:String {
        if !vm.safety.featureBool("enabled") { return featureText("SOS wird gerade eingerichtet. Deinen Notfallpass findest du in der Übersicht.","SOS is being set up. Find your safety pass in the overview.") }
        if !vm.safety.featureBool("profileReady") { return featureText("Vervollständige zuerst deinen Notfallpass.","First complete your safety pass.") }
        return featureText("Füge im Notfallpass mindestens einen bestätigten Kontakt hinzu.","Add at least one confirmed contact in your safety pass.")
    }
}
private struct SafetyPassView:View {
    @ObservedObject var vm:SafetyViewModel
    @State private var email=""
    @State private var first=""
    @State private var last=""
    @State private var guardianEmail=""
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            FeatureCard(title:featureText("Dein Name","Your name")) {
                Text(featureText("Damit deine Kontakte wissen, von wem ein SOS kommt. Keine Postanschrift und kein Briefcode nötig.","So your contacts know who sent an SOS. No postal address or letter code needed.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                if vm.safety.featureBool("guardianRequired") && !vm.safety.featureBool("guardianApproved") {
                    Text(featureText("Für den Notfallbereich ist zuerst die Zustimmung einer sorgeberechtigten Person nötig.","A legal guardian must approve the safety feature first."))
                    TextField(featureText("E-Mail der sorgeberechtigten Person","Guardian email"),text:$guardianEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    Button(featureText("Zustimmung anfragen","Request consent")) {Task {await vm.perform {_=try await vm.call("inviteSafetyGuardian",["email":guardianEmail]);vm.message=featureText("Einladung gesendet.","Invitation sent.")}}}.disabled(vm.busy || !guardianEmail.contains("@"))
                } else {
                    TextField(featureText("Vorname","First name"),text:$first).textContentType(.givenName).textFieldStyle(.roundedBorder)
                    TextField(featureText("Nachname","Last name"),text:$last).textContentType(.familyName).textFieldStyle(.roundedBorder)
                    Button(featureText("Name speichern","Save name")) {Task {await vm.perform {_=try await vm.call("saveSafetyPass",["firstName":first,"lastName":last]);try await vm.refreshNow()}}}.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || first.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || last.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
            FeatureCard(title:featureText("Deine Notfallkontakte","Your emergency contacts")) {
                Text(featureText("Bis zu drei Personen. Sie bestätigen deine Einladung per E-Mail und brauchen kein Konto. Dabei können sie zusätzlich WhatsApp-Meldungen an ihre Handynummer einschalten.","Up to three people. They accept your email invitation and do not need an account. They can also turn on WhatsApp alerts to their mobile number.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                ForEach(vm.safety.featureRows("contacts"),id:\.featureIdentity) { contact in
                    HStack { VStack(alignment:.leading,spacing:4) { Text(contact.featureString("email"));Text(featureStatus(contact.featureString("status"))).font(.caption).foregroundColor(AppColor.textSecondary)
                        // WhatsApp schaltet der Kontakt selbst auf seiner Bestätigungsseite frei (eigene Nummer, eigene Zustimmung).
                        if contact.featureBool("whatsapp") { Label(featureText("Auch per WhatsApp","Also via WhatsApp")+" "+contact.featureString("whatsappPhone"),systemImage:"message.fill").font(.caption).foregroundColor(AppColor.accent) } };Spacer();Button(role:.destructive) { Task { await vm.remove(contact.featureString("id")) } } label: { Image(systemName:"trash").padding(10) } }
                }
                TextField(featureText("E-Mail-Adresse","Email address"),text:$email).keyboardType(.emailAddress).textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                Button(featureText("Kontakt einladen","Invite contact")) { let recipient=email;Task { await vm.invite(recipient);if vm.message==nil {email=""} } }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || !email.contains("@") || vm.safety.featureRows("contacts").count>=3 || !vm.safety.featureBool("profileReady"))
            }
            FeatureCard(title:featureText("SOS von Kontakten empfangen","Receive contact SOS alerts")) {
                Toggle(featureText("Akustische SOS-Warnungen erlauben","Allow audible SOS alerts"),isOn:Binding(get:{vm.safety.featureBool("receiveEmergencyAlarms")},set:{value in Task {await vm.perform {_=try await vm.call("saveEmergencyAlertPreference",["enabled":value]);try await vm.refreshNow()}}})).disabled(vm.busy).tint(AppColor.accent)
                Text(featureText("Nur wenn du als bestätigter Notfallkontakt hinterlegt bist. iPhone-Pushs benötigen eine von Apple unterstützte Push-Signierung. Eine E-Mail allein kann dein Handy nicht klingeln lassen.","Only for people who added you as a confirmed emergency contact. iPhone pushes require Apple-supported push signing. Email alone cannot make your phone ring.")).font(.caption).foregroundColor(AppColor.textSecondary)
                PushReadinessView()
            }
            CallStationSetupView()
            OfflineSOSCard()
            legalLinks(vm.postal)
        }.onAppear {first=vm.safety.featureString("firstName");last=vm.safety.featureString("lastName")}.padding(20) }.background(RVBackdrop()).foregroundColor(AppColor.textPrimary).navigationTitle(featureText("Notfallpass","Safety pass")).navigationBarTitleDisplayMode(.inline).toast($vm.message)
    }
}
struct SafetyRideView:View {
    private var startHint: String? {
        if vm.safety.isEmpty { return featureText("Sicherheitsstatus wird geladen …", "Loading safety status …") }
        if !vm.safety.featureBool("enabled") { return featureText("Der Sicherheitsbereich ist momentan nicht verfügbar.", "Safety features are currently unavailable.") }
        if vm.safety.featureBool("guardianRequired") && !vm.safety.featureBool("guardianApproved") { return featureText("Die Zustimmung deiner sorgeberechtigten Person fehlt noch. Prüfe die Einladung im Notfallpass.", "Your guardian's consent is still missing. Check the invitation in your safety pass.") }
        if !vm.safety.featureBool("profileReady") { return featureText("Speichere Vorname und Nachname im Notfallpass.", "Save your first and last name in your safety pass.") }
        if !vm.safety.featureRows("contacts").contains(where: { $0.featureString("status") == "CONFIRMED" }) { return featureText("Dein Notfallkontakt muss die Einladung per E-Mail bestätigen. Hinzufügen allein reicht noch nicht.", "Your emergency contact must confirm the email invitation. Adding a contact alone is not enough.") }
        if !consent { return featureText("Erlaube Standort und Bewegung für diese Fahrt.", "Allow location and motion for this ride.") }
        return nil
    }
    @ObservedObject var vm:SafetyViewModel
    @ObservedObject private var ride=RideSafetyMonitor.shared
    @State private var consentLocal=false
    /// Die Zustimmung wird einmal beim Server gespeichert (consentAccepted); der Schalter gilt nur, bis sie vorliegt.
    private var consent:Bool { consentLocal || vm.safety.featureBool("consentAccepted") }
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            RideStatusCard()
            FeatureCard(title:featureText("Deine Fahrt","Your ride")) {
                Text(featureText("Standort und Bewegung bleiben während der normalen Fahrt auf deinem Gerät. Erst eine Sicherheitsmeldung teilt die letzte Position.","Location and motion stay on your device during an ordinary ride. Only a safety alert shares the latest position.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                if !vm.safety.featureBool("consentAccepted") { Toggle(featureText("Standort und Bewegung für diese Fahrt verwenden","Use location and motion for this ride"),isOn:$consentLocal).tint(AppColor.accent) }
                Button(featureText("Fahrt starten","Start ride")) { Task {await ride.begin(mode:.ride)} }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || !consent || !vm.safety.featureBool("enabled") || !vm.safety.featureBool("profileReady") || !vm.safety.featureRows("contacts").contains {$0.featureString("status")=="CONFIRMED"})
                if let hint = startHint { Text(hint).font(.footnote).foregroundColor(AppColor.textSecondary) }
                Button(featureText("Fahrt beenden","Finish ride")) {Task {await ride.finish();await vm.refresh()}}.frame(maxWidth:.infinity,minHeight:44)
                if !ride.status.isEmpty {Text(ride.status).font(.subheadline)}
            }
            FeatureCard(title:featureText("Sturzerkennung","Fall detection"),beta:true) {
                Text(featureText("Optional während einer aktiven Fahrt: Ein auffälliger Aufprall mit anschließendem Stillstand und Ruhe kann einen SOS-Countdown von 30 Sekunden starten. Du kannst ihn mit „Mir geht’s gut“ abbrechen. Ein einzelner Ruck reicht nicht aus.","Optional during an active ride: an unusual impact followed by a stop and stillness can start a 30-second SOS countdown. Cancel it with I am safe. A single jolt is not enough.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                Toggle(featureText("Sturzerkennung erlauben","Allow fall detection"),isOn:Binding(get:{vm.safety.featureBool("fallDetectionOptIn")},set:{value in Task {await vm.fallDetection(value)}})).tint(AppColor.accent).disabled(vm.busy || !vm.safety.featureBool("profileReady") || !ride.motionAvailable)
                // Ehrlicher Hinweis: Der persönliche Schalter allein reicht nicht, solange die automatische Erkennung global aus ist.
                if vm.safety.featureBool("fallDetectionOptIn") && !vm.safety.featureBool("fallDetectionEnabled") {
                    Text(featureText("Achtung: Die Sturzerkennung ist derzeit nicht aktiv, weil die automatische Erkennung in der SOS-Verwaltung noch nicht freigeschaltet ist. Manuelles SOS funktioniert.", "Note: fall detection is currently inactive because automatic detection is not yet enabled in SOS administration. Manual SOS works."))
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.warning)
                }
                Text(featureText("Mit dem Einschalten erlaubst du ausdrücklich, mögliche Sturzhinweise und im Alarmfall deine letzte Position an deine bestätigten Kontakte weiterzugeben. Dafür sind keine Lernfahrten nötig. Die Erkennung kann Stürze übersehen oder Fehlalarme auslösen.","Enabling this explicitly permits possible fall indications and, in an alert, your latest location to be shared with confirmed contacts. No learning rides are required for fall detection. It may miss falls or produce false alarms.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                if !ride.motionAvailable {Text(featureText("Auf diesem Gerät ist kein geeigneter Bewegungssensor verfügbar. Manuelles SOS bleibt möglich.","This device has no suitable motion sensor. Manual SOS remains available.")).font(.footnote)}
            }
            FallTestCard(rideActive: ride.rideActive)
            DisclosureGroup(featureText("Automatische Erkennung","Automatic detection")) {
                VStack(alignment:.leading,spacing:14) {
                    Text(featureText("Optional: mindestens drei geeignete Lernfahrten. Mit der Aktivierung willigst du ausdrücklich in die Verarbeitung von Standort, Bewegung und möglichen Sturzhinweisen sowie deren Weitergabe bei einem Alarm an deine bestätigten Kontakte ein.","Optional: at least three suitable learning rides. By enabling this, you explicitly consent to location, motion and possible fall information being processed and shared with confirmed contacts in an alert.")).font(.footnote)
                    Toggle(featureText("Lernfahrten erlauben","Allow learning rides"),isOn:Binding(get:{vm.safety.featureBool("autoOptIn")},set:{value in if !value {ride.disableAutomatic()};Task {await vm.auto(value)}})).disabled(vm.busy || !vm.safety.featureBool("profileReady"))
                    if vm.safety.featureBool("autoDetectionEnabled") && vm.safety.featureBool("autoOptIn") && vm.safety.featureRecord("learning").featureNumber("count")>=3 {
                        Button(featureText("Automatisch erkennen","Detect automatically")) {Task {await ride.begin(mode:.automatic)}}.buttonStyle(SafetyPrimaryStyle()).disabled(!consent)
                    }
                }.padding(.top,14)
            }.padding(20).background(AppColor.surface,in:RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous)).tint(AppColor.accent)
        }.padding(20) }.background(RVBackdrop()).foregroundColor(AppColor.textPrimary).navigationTitle(featureText("Fahrt & Sicherheit","Ride & safety")).navigationBarTitleDisplayMode(.inline).toast($vm.message)
    }
}
extension Dictionary where Key==String,Value==Any { var featureIdentity:String {featureString("id")} }
@ViewBuilder private func legalLinks(_ state:[String:Any])->some View {
    HStack(spacing:22) {
        if let url=URL(string:state.featureString("privacyUrl")),url.scheme=="https" { Link(featureText("Datenschutz","Privacy"),destination:url) }
        if let url=URL(string:state.featureString("termsUrl")),url.scheme=="https" { Link(featureText("Nutzungsbedingungen","Terms"),destination:url) }
    }.font(.caption).tint(AppColor.textSecondary)
}
struct PostalVerificationView:View {
    @ObservedObject var vm:SafetyViewModel
    @State private var firstName=""
    @State private var lastName=""
    @State private var street=""
    @State private var postcode=""
    @State private var city=""
    @State private var code=""
    @State private var guardianEmail=""
    @State private var accepted=false
    private var request:[String:Any] {vm.postal.featureRecord("request")}
    private var canRequest:Bool {request.isEmpty || ["VERIFIED","CANCELLED"].contains(request.featureString("status")) || (request.featureNumber("expiresAt")>0 && request.featureNumber("expiresAt")<Date().timeIntervalSince1970*1000)}
    var body:some View {
        Form {
            if vm.postal.featureBool("guardianRequired") && !vm.postal.featureBool("guardianApproved") {
                Section(featureText("Zustimmung der Eltern","Guardian consent")) {
                    Text(featureText("Unter 16 oder ohne Altersangabe brauchen wir vor der Adressaufnahme die Zustimmung einer sorgeberechtigten Person.","For users under 16 or without age information, a legal guardian must consent before we collect an address."))
                    TextField(featureText("E-Mail der sorgeberechtigten Person","Guardian email"),text:$guardianEmail).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    Button(featureText("Einladung senden","Send invitation")) {Task {await vm.perform {_=try await vm.call("inviteSafetyGuardian",["email":guardianEmail]);vm.message=featureText("Einladung gesendet.","Invitation sent.")}}}.disabled(vm.busy || !guardianEmail.contains("@"))
                }
            } else {
                if vm.safety.featureBool("profileReady") {
                    Section { Label(featureText("Postanschrift bestätigt","Postal address confirmed"),systemImage:"checkmark.seal.fill"); Text(featureText("Gilt für dein Konto auf Android und iOS. Ein weiterer Briefcode ist nicht erforderlich.","Applies to your account on Android and iOS. No further letter code is required.")).font(.footnote) }
                }
                if !request.isEmpty {
                    Section(featureText("Dein Brief","Your letter")) {
                        Label(featureStatus(request.featureString("status")),systemImage:request.featureString("status")=="VERIFIED" ? "checkmark.seal.fill":"envelope")
                        if !request.featureString("trackingNumber").isEmpty {LabeledContent(featureText("Sendungsnummer","Tracking number"),value:request.featureString("trackingNumber"))}
                        if request.featureString("status")=="SENT" {
                            Text(featureText("Codeeingabe ab ","Enter your code from ")+Date(timeIntervalSince1970:request.featureNumber("inputAvailableAt")/1000).formatted()).font(.footnote)
                            TextField(featureText("Briefcode eingeben","Enter letter code"),text:$code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                            Button(featureText("Anschrift bestätigen","Verify address")) {Task {await vm.verify(code)}}.disabled(vm.busy || code.count != 8 || Date().timeIntervalSince1970*1000<request.featureNumber("inputAvailableAt"))
                        }
                    }
                }
                if canRequest && !vm.safety.featureBool("profileReady") {
                    Section(featureText("Wohin dürfen wir schreiben?","Where should we send it?")) {
                        TextField(featureText("Vorname","First name"),text:$firstName).textContentType(.givenName)
                        TextField(featureText("Nachname","Last name"),text:$lastName).textContentType(.familyName)
                        TextField(featureText("Straße und Hausnummer","Street and house number"),text:$street).textContentType(.streetAddressLine1)
                        TextField(featureText("Postleitzahl","Postal code"),text:$postcode).textContentType(.postalCode).keyboardType(.numberPad)
                        TextField(featureText("Stadt","City"),text:$city).textContentType(.addressCity)
                    }
                    Section {
                        Text(featureText("Kostenlos. Nur innerhalb Deutschlands. Deine Adresse wird nicht in deinem öffentlichen Profil angezeigt.","Free of charge. Germany only. Your address is not displayed on your public profile.")).font(.footnote)
                        legalLinks(vm.postal)
                        Toggle(featureText("Ich möchte meine Anschrift per Brief bestätigen.","I would like to verify my address by letter."),isOn:$accepted)
                        Button(featureText("Kostenlosen Brief anfordern","Request free letter")) {Task {await vm.request(["firstName":firstName,"lastName":lastName,"street":street,"postcode":postcode,"city":city,"acceptPostalTerms":accepted])}}.buttonStyle(SafetyPrimaryStyle()).listRowBackground(Color.clear).disabled(vm.busy || !accepted || firstName.isEmpty || lastName.isEmpty || street.isEmpty || postcode.count != 5 || city.isEmpty || !vm.postal.featureBool("configured"))
                        if !vm.postal.featureBool("configured") {Text(featureText("Die Briefanfragen werden gerade eingerichtet.","Letter requests are being set up.")).font(.caption)}
                    }
                }
            }
            Section {Button(featureText("Status aktualisieren","Refresh status")) {Task {await vm.refresh()}}}
        }.navigationTitle(featureText("Postanschrift","Postal address")).navigationBarTitleDisplayMode(.inline).tint(AppColor.accent).toast($vm.message)
    }
}
struct PostalAdminView:View {
    @StateObject private var vm=SafetyViewModel()
    @State private var query=""
    @State private var filter=0
    @State private var showExport=false
    private var filtered:[[String:Any]] {vm.queue.filter {item in
        let status=item.featureString("status"),address=item.featureRecord("address")
        let matches=filter==2 || (filter==0 && ["REQUESTED","PRINTED"].contains(status)) || (filter==1 && ["SENT","VERIFIED"].contains(status))
        return matches && (query.isEmpty || [address.featureString("firstName"),address.featureString("lastName"),address.featureString("city"),item.featureString("trackingNumber")].joined(separator:" ").localizedCaseInsensitiveContains(query))
    }}
    var body:some View {
        ScrollView {LazyVStack(spacing:16) {
            Picker(featureText("Anfragen","Requests"),selection:$filter) {Text(featureText("Offen","Pending")).tag(0);Text(featureText("Versandt","Sent")).tag(1);Text(featureText("Alle","All")).tag(2)}.pickerStyle(.segmented)
            if vm.busy {ProgressView().tint(AppColor.accent)}
            ForEach(filtered,id:\.featureIdentity) {PostalQueueCard(item:$0,vm:vm)}
            if filtered.isEmpty && !vm.busy {VStack(spacing:10) {Image(systemName:"tray").font(.largeTitle);Text(featureText("Keine passenden Briefanfragen.","No matching letter requests."))}.foregroundColor(AppColor.textSecondary).padding(40)}
            Button(featureText("Weitere laden","Load more")) {Task {await vm.loadAdmin(reset:false)}}.padding(12).disabled(vm.busy)
        }.padding(20)}.background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Briefanfragen","Letter requests")).navigationBarTitleDisplayMode(.inline)
        .searchable(text:$query,prompt:featureText("Name oder Stadt","Name or city"))
        .toolbar {ToolbarItem(placement:.navigationBarTrailing) {NavigationLink {PostalSettingsView(vm:vm)} label: {Image(systemName:"gearshape")}}}
        .task {await vm.loadAdmin()}.refreshable {await vm.loadAdmin()}.toast($vm.message)
        .onChange(of:vm.exportURL) {showExport = $0 != nil}
        .sheet(isPresented:$showExport,onDismiss:{if let url=vm.exportURL {try? FileManager.default.removeItem(at:url)};vm.exportURL=nil}) {if let url=vm.exportURL {PostalPDFShare(url:url)}}
    }
}
private struct PostalQueueCard:View {
    let item:[String:Any]
    @ObservedObject var vm:SafetyViewModel
    @State private var tracking=""
    @State private var reject=false
    private var pending:Bool {["REQUESTED","PRINTED"].contains(item.featureString("status"))}
    var body:some View {
        let address=item.featureRecord("address")
        FeatureCard(title:address.featureString("firstName")+" "+address.featureString("lastName")) {
            Text(address.featureString("street")+"\n"+address.featureString("postcode")+" "+address.featureString("city")).font(.subheadline).foregroundColor(AppColor.textSecondary)
            Text(featureStatus(item.featureString("status"))).font(.caption.weight(.semibold)).foregroundColor(AppColor.accent)
            if pending {
                Button {Task {await vm.download(item.featureString("id"))}} label: {Label(featureText("Brief herunterladen","Download letter"),systemImage:"arrow.down.doc")}.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy)
                TextField(featureText("Sendungsnummer eintragen","Enter tracking number"),text:$tracking).textFieldStyle(.roundedBorder).textInputAutocapitalization(.characters)
                Button(featureText("Versand speichern","Save dispatch")) {Task {await vm.dispatch(item.featureString("id"),action:"sent",tracking:tracking)}}.font(.headline).frame(maxWidth:.infinity,minHeight:48).background(Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:14)).disabled(vm.busy || tracking.replacingOccurrences(of:" ",with:"").count<10)
                Button(featureText("Anfrage ablehnen","Decline request"),role:.destructive) {reject=true}.font(.caption).frame(maxWidth:.infinity,minHeight:40)
            } else if !item.featureString("trackingNumber").isEmpty {Text(item.featureString("trackingNumber")).font(.subheadline.monospaced())}
        }.onAppear {tracking=item.featureString("trackingNumber")}
        .confirmationDialog(featureText("Briefanfrage ablehnen?","Decline this request?"),isPresented:$reject) {Button(featureText("Ablehnen","Decline"),role:.destructive) {Task {await vm.dispatch(item.featureString("id"),action:"cancel")}}}
    }
}
private struct PostalSettingsView:View {
    @ObservedObject var vm:SafetyViewModel
    @State private var name=""
    @State private var street=""
    @State private var postcode=""
    @State private var city=""
    @State private var enabled=false
    var body:some View {
        Form {
            Section(featureText("Briefanfragen","Letter requests")) {Toggle(featureText("Kostenlose Briefe annehmen","Accept free letter requests"),isOn:$enabled)}
            Section(featureText("Absender auf dem Brief","Sender on the letter")) {
                TextField(featureText("Name","Name"),text:$name)
                TextField(featureText("Straße und Hausnummer","Street and house number"),text:$street)
                TextField(featureText("Postleitzahl","Postal code"),text:$postcode)
                TextField(featureText("Stadt","City"),text:$city)
                Button(featureText("Speichern","Save")) {Task {await vm.saveIssuer(["name":name,"street":street,"postcode":postcode,"city":city],enabled:enabled)}}
            }
            Section(featureText("Weitere Verwaltung","More settings")) {SafetyAdminPanels(vm:vm)}
        }.navigationTitle(featureText("Einrichtung","Setup")).navigationBarTitleDisplayMode(.inline).tint(AppColor.accent).toast($vm.message)
        .onAppear {let sender=vm.settings.featureRecord("sender");name=sender.featureString("name");street=sender.featureString("street");postcode=sender.featureString("postcode");city=sender.featureString("city");enabled=vm.settings.featureBool("enabled")}
    }
}
private struct PostalPDFShare:UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context)->UIActivityViewController {UIActivityViewController(activityItems:[url],applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}
func featureStatus(_ value:String)->String {
    switch value {
    case "REQUESTED","PRINTED":return featureText("Brief wird vorbereitet","Letter being prepared")
    case "SENT":return featureText("Brief unterwegs","Letter on its way")
    case "VERIFIED":return featureText("Anschrift bestätigt","Address verified")
    case "CANCELLED":return featureText("Anfrage abgelehnt","Request declined")
    case "INVITED":return featureText("Einladung offen","Invitation pending")
    case "CONFIRMED":return featureText("Kontakt bestätigt","Contact confirmed")
    case "REVOKED":return featureText("Zugang widerrufen","Access revoked")
    case "PENDING":return featureText("Prüfung offen","Review pending")
    case "APPROVED":return featureText("Freigeschaltet","Approved")
    default:return value
    }
}

struct SafetyControlView: View {
    @StateObject private var vm=SafetyViewModel()
    var body: some View {
        ScrollView {SafetyAdminPanels(vm:vm).padding(20)}.background(AppColor.background).foregroundColor(AppColor.textPrimary).navigationTitle(featureText("SOS-Verwaltung","SOS administration")).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar).toast($vm.message)
    }
}

private struct SafetyIncidentStatus:View {
    let incident:[String:Any]
    let serverNow:Double
    @State private var received=Date()
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) {context in
            let remaining=max(0,(incident.featureNumber("dispatchAt")-serverNow)/1000-context.date.timeIntervalSince(received))
            if remaining>0 {Text("SOS: \(Int(ceil(remaining))) s").font(.headline).foregroundColor(AppColor.accent)}
            else if incident.featureNumber("viewerOpenedAt")>0 {Text(featureText("Ein Kontakt hat den geschützten Standort geöffnet.","A contact opened the protected location."))}
            else if incident.featureString("deliveryState")=="ACCEPTED_BY_MAIL_PROVIDER" {Text(featureText("E-Mail vom Versanddienst angenommen. Zustellung und Lesen sind nicht bestätigt.","Email accepted by the mail provider. Delivery and reading are not confirmed."))}
            else if incident.featureString("deliveryState")=="RETRY_PENDING" {Text(featureText("E-Mail-Versand wird erneut versucht. Bitte Kontakt direkt erreichen, wenn nötig.","Email submission will be retried. Contact the person directly if needed."))}
            else {Text(featureText("E-Mail-Versand wird vorbereitet.","Preparing email submission."))}
        }.onChange(of:serverNow){_ in received=Date()}
    }
}

struct BetaBadge:View {
    var body:some View {Text("Beta").font(.caption2.weight(.semibold)).foregroundColor(AppColor.accent).padding(.horizontal,7).padding(.vertical,3).background(AppColor.pulse.opacity(0.12),in:Capsule())}
}
