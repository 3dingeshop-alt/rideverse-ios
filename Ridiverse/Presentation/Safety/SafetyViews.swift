import SwiftUI
import Combine
import FirebaseFunctions
import UIKit

/// Zweisprachige Texte: Der deutsche Text dient als Schlüssel in `Localizable.strings`. Gibt es
/// dort eine Übersetzung für die aktuelle Sprache, wird sie verwendet; sonst Deutsch bzw. Englisch.
func featureText(_ de: String, _ en: String) -> String {
    // Eigene Wahl unter ☰ → Sprache geht vor.
    switch AppLanguage.current {
    case .german: return de
    case .english: return en
    case .system: break
    }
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
    /// Karte, SOS-Bildschirm und Einrichtung haben je ein eigenes ViewModel; ein neuer Stand gilt für alle.
    private static let statusChanged = Notification.Name("rideverse.safetyStatusChanged")
    private var statusObserver: AnyCancellable?
    init() {
        // Zuletzt bekannte SOS-Einstellungen sofort anzeigen – auch offline, bevor der Server antwortet.
        if let cached = SafetyStatusCache.load() { safety = cached; postal = cached; LocalRideSettings.cache(cached) }
        statusObserver = NotificationCenter.default.publisher(for: Self.statusChanged).sink { [weak self] note in
            guard let self, note.object as? SafetyViewModel !== self, let state = note.userInfo?["state"] as? [String: Any] else { return }
            self.safety = state; self.postal = state
        }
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
    func refreshNow() async throws { safety = try await call("getSafetyStatus"); postal = safety; SafetyStatusCache.save(safety); NotificationCenter.default.post(name: Self.statusChanged, object: self, userInfo: ["state": safety]);LocalRideSettings.cache(safety); OfflineSOS.shared.rememberEligibility(safety); RideSafetyMonitor.shared.setFallDetection(safety.featureBool("fallDetectionEnabled"), optIn: safety.featureBool("fallDetectionOptIn")) }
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
    let content: () -> Content
    init(title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.m) { HStack(spacing:RVSpacing.s) {Text(title).font(.headline).foregroundColor(AppColor.textPrimary)}; content() }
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
/// SOS-Bildschirm (von der Karte aus geöffnet): Auslöser, Fahrt starten bzw. nur aufzeichnen, Einrichten.
struct SafetyView: View {
    @StateObject private var vm = SafetyViewModel()
    @ObservedObject private var ride = RideSafetyMonitor.shared
    private var hasIncident: Bool {
        let incident = vm.safety.featureRecord("incident")
        return !incident.isEmpty && !ride.isEnding(incident.featureString("id"))
    }
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:RVSpacing.xl) {
            if hasIncident {
                NavigationLink {SafetyRideView(vm:vm)} label:{Label(featureText("Aktive Sicherheitsmeldung öffnen","Open active safety alert"),systemImage:"exclamationmark.circle").font(.headline).foregroundColor(AppColor.error).frame(maxWidth:.infinity,alignment:.leading).rvCard()}.buttonStyle(.plain)
            }
            RideStatusCard()
            SafetySOSCard(vm:vm)
            RideStartButtons()
            NavigationLink { SafetySetupView(vm:vm) } label: { Text(featureText("SOS einrichten","Set up SOS")).font(.headline).frame(maxWidth:.infinity,minHeight:44) }
            VStack(spacing: 0) {
                RVGroup {
                    NavigationLink { SafetyRideView(vm: vm) } label: {
                        RVListRow(icon: "figure.outdoor.cycle", title: featureText("Fahrt", "Ride"), subtitle: featureText("Starten, Status, automatischer Start", "Start, status, automatic start"))
                    }.buttonStyle(.plain)
                    RVDivider()
                    NavigationLink { RideLogView() } label: {
                        RVListRow(icon: "chart.xyaxis.line", title: featureText("Meine Fahrten", "My rides"), subtitle: featureText("Strecke, Dauer und Geschwindigkeit", "Distance, duration and speed"))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, -RVSpacing.l)
            Text(featureText("Kein Ersatz für 112. Erkennung und Zustellung sind nicht garantiert.","Not a replacement for emergency services. Detection and delivery are not guaranteed.")).font(.caption).foregroundColor(AppColor.textSecondary)
            legalLinks(vm.postal)
        }.padding(RVSpacing.xl) }.background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle("SOS").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.navigationBarTrailing) { Button { Task { await vm.refresh() } } label: { Image(systemName:"arrow.clockwise") }.disabled(vm.busy) } }
        .task {AlarmAttention.prepareFlash();await vm.refresh();while !Task.isCancelled {try? await Task.sleep(nanoseconds:5_000_000_000);if !vm.safety.featureRecord("incident").isEmpty {await vm.refresh()}}}.refreshable { await vm.refresh() }.toast($vm.message)
        .onChange(of: ride.stopping) { stopping in if !stopping { Task { await vm.refresh() } } }
    }
}

/// „Fahrt starten“ (mit Sturzerkennung und SOS) und „Nur aufzeichnen“.
struct RideStartButtons: View {
    @ObservedObject private var ride = RideSafetyMonitor.shared
    var body: some View {
        VStack(spacing: RVSpacing.s) {
            if ride.rideActive {
                Button(featureText("Fahrt beenden", "Finish ride")) { Task { await ride.finish() } }.buttonStyle(SafetyPrimaryStyle())
                if ride.recordOnly {
                    Text(featureText("Es wird nur aufgezeichnet – ohne Sturzerkennung.", "Recording only – no fall detection."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            } else {
                HStack(spacing: RVSpacing.s) {
                    Button { Task { await ride.begin(mode: .ride) } } label: { Label(featureText("Fahrt starten", "Start ride"), systemImage: "play.fill") }
                        .buttonStyle(SafetyPrimaryStyle())
                    Button { Task { await ride.begin(mode: .record) } } label: {
                        Label(featureText("Nur aufzeichnen", "Record only"), systemImage: "record.circle")
                            .font(.headline).foregroundColor(AppColor.textPrimary).frame(maxWidth: .infinity, minHeight: 52)
                            .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
                    }.buttonStyle(RVPressStyle())
                }
            }
        }
    }
}

private struct SafetySOSCard:View {
    @ObservedObject var vm:SafetyViewModel
    @ObservedObject private var ride = RideSafetyMonitor.shared
    /// Was der Nutzer hier schon beendet hat, wird nicht noch einmal angezeigt.
    private var incident: [String: Any] {
        let record = vm.safety.featureRecord("incident")
        return ride.isEnding(record.featureString("id")) ? [:] : record
    }
    private func cancelSos() { Task { await ride.cancelAlert(); if !incident.isEmpty { await vm.perform { _=try await vm.call("stopSafetyAlert",["incidentId":vm.safety.featureRecord("incident").featureString("id")]);try await vm.refreshNow() } } } }
    var body:some View {
        VStack(spacing:14) {
            if ride.stopUnconfirmed {
                Label(RideSafetyMonitor.stopUnconfirmedText, systemImage: "wifi.exclamationmark")
                    .font(.footnote).foregroundColor(AppColor.warning).frame(maxWidth: .infinity, alignment: .leading)
            }
            if ride.hasAlert || !incident.isEmpty {
                SafetyIncidentStatus(incident:incident,serverNow:vm.safety.featureNumber("serverNow"))
                CaretakerStatusView(incident:incident)
                Button(featureText("Mir geht’s gut · Beenden","I am safe · Stop sharing")) { cancelSos() }.buttonStyle(SafetyPrimaryStyle())
            } else {
                SOSButton(safety: vm.safety) { Task { await ride.begin(mode: .alert) } }
            }
        }
    }
}
/// Ein Tipp löst aus: Countdown (abbrechbar), dann werden die Kontakte alarmiert. Ohne Einrichtung führt der Knopf dorthin.
struct SOSButton: View {
    let safety: [String: Any]
    var onTrigger: () -> Void
    @ObservedObject private var relay = OfflineSOS.shared
    static func ready(_ safety: [String: Any]) -> Bool {
        safety.featureBool("enabled") && safety.featureBool("profileReady") && safety.featureBool("consentAccepted")
            && safety.featureRows("contacts").contains { $0.featureString("status") == "CONFIRMED" }
    }
    private var ready: Bool { relay.canStartOffline || Self.ready(safety) }
    var body: some View {
        VStack(spacing: RVSpacing.s) {
            Button(action: onTrigger) {
                Label("SOS", systemImage: "cross.case.fill").font(.title.weight(.black)).foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(AppColor.signalGradient, in: RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
                    .opacity(ready ? 1 : 0.4)
            }.buttonStyle(RVPressStyle()).disabled(!ready)
            Text(ready ? featureText("Ein Tipp startet 60 Sekunden Countdown. Du kannst abbrechen.", "One tap starts a 60 second countdown. You can cancel.")
                       : featureText("SOS ist noch nicht eingerichtet.", "SOS is not set up yet."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }
}
struct SafetyRideView:View {
    @ObservedObject var vm:SafetyViewModel
    @ObservedObject private var ride=RideSafetyMonitor.shared
    @State private var localAuto=LocalRideSettings.autoOptIn
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            RideStatusCard()
            FeatureCard(title:featureText("Deine Fahrt","Your ride")) {
                Text(featureText("Standort und Bewegung bleiben während der normalen Fahrt auf deinem Gerät. Erst eine Sicherheitsmeldung teilt die letzte Position.","Location and motion stay on your device during an ordinary ride. Only a safety alert shares the latest position.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                Text(featureText("Fahren funktioniert auch ohne eingerichtetes SOS und ohne Serververbindung.","Rides work without SOS setup and without a server connection.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                RideStartButtons()
                if !ride.status.isEmpty {Text(ride.status).font(.subheadline)}
            }
            // Feste Karte statt DisclosureGroup: Beim Aufklappen wurde der Schalter abgeschnitten bzw. ruckelte.
            FeatureCard(title:featureText("Automatische Erkennung","Automatic detection")) {
                VStack(alignment:.leading,spacing:14) {
                    Text(featureText("Optional nach drei geeigneten Lernfahrten: Die App erkennt eine Fahrt aus Standort und Bewegung. Die Lernwerte bleiben auf diesem Gerät. SOS und Sturzerkennung benötigen weiterhin ihre eigene Einrichtung.","Optional after three suitable learning rides: detect rides from location and motion. Learning values stay on this device. SOS and fall detection still need their own setup.")).font(.footnote)
                    Toggle(featureText("Automatische Fahrterkennung erlauben","Allow automatic ride detection"),isOn:Binding(get:{localAuto},set:{value in localAuto=value;LocalRideSettings.setAuto(value);if !value {ride.disableAutomatic()}}))
                    if localAuto && LocalRideSettings.count>=3 {
                        Button(featureText("Automatisch erkennen","Detect automatically")) {Task {await ride.begin(mode:.automatic)}}.buttonStyle(SafetyPrimaryStyle())
                    }
                }
            }.tint(AppColor.accent)
        }.padding(20) }.background(RVBackdrop()).foregroundColor(AppColor.textPrimary).navigationTitle(featureText("Fahrt & Sicherheit","Ride & safety")).navigationBarTitleDisplayMode(.inline).toast($vm.message)
    }
}
extension Dictionary where Key==String,Value==Any { var featureIdentity:String {featureString("id")} }
@ViewBuilder func legalLinks(_ state:[String:Any])->some View {
    HStack(spacing:22) {
        if let url=URL(string:state.featureString("privacyUrl")),url.scheme=="https" { Link(featureText("Datenschutz","Privacy"),destination:url) }
        if let url=URL(string:state.featureString("termsUrl")),url.scheme=="https" { Link(featureText("Nutzungsbedingungen","Terms"),destination:url) }
    }.font(.caption).tint(AppColor.textSecondary)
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

