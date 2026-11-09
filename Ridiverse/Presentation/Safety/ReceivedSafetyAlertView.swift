import SwiftUI
import FirebaseAuth

@MainActor final class ReceivedSafetyRouter:ObservableObject {
    static let shared=ReceivedSafetyRouter()
    @Published var incidentId:String?
    private var ended:Set<String>=[]
    func open(_ id:String){guard id.range(of:"^[A-Za-z0-9]{10,40}$",options:.regularExpression) != nil else{return};CountdownAudio.shared.stop(key:id);incidentId=id}
    func ring(_ id:String,until:Double){guard !ended.contains(id) else{return};let seconds=until/1000-Date().timeIntervalSince1970;guard seconds>0,seconds<=65 else{return};CountdownAudio.shared.start(key:id,seconds:seconds)}
    func stop(_ id:String){ended.insert(id);CountdownAudio.shared.stop(key:id);if ended.count>200 {ended=[id]}}
}
struct ReceivedSafetyAlertView:View {
    let incidentId:String
    @State private var state:[String:Any]=[:]
    @State private var failed=false
    @State private var retry=0
    @StateObject private var api=SafetyViewModel()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {VStack(alignment:.leading,spacing:20) {
                Text(state.featureString("displayName")).font(.largeTitle.bold())
                Text(featureText("Der Ton auf deinem Gerät ist aus. Die Sicherheitsmeldung der anderen Person bleibt aktiv.","Sound on your device is muted. The other person's safety alert remains active."))
                if failed {
                    Text(featureText("Die Meldung ist beendet, nicht freigegeben oder gerade nicht erreichbar.","This alert has ended, is not shared with you, or cannot be reached."))
                    Button(featureText("Erneut prüfen","Try again")){retry+=1}
                } else if state.featureBool("pending") {
                    Text(featureText("SOS-Countdown läuft. Vor Ablauf wird kein Standort geteilt.","SOS countdown in progress. Location is not shared until it ends."))
                } else if !state.isEmpty {
                    let point=state.featureRecord("location")
                    if let lat=point["latitude"] as? Double,let lon=point["longitude"] as? Double,(-90...90).contains(lat),(-180...180).contains(lon),let url=URL(string:"https://maps.apple.com/?ll=\(lat),\(lon)") {
                        Text(featureText("Letzte Position · keine durchgehende Verfolgung garantiert","Latest location · continuous tracking is not guaranteed"))
                        Link(featureText("Standort auf Karte öffnen","Open location on map"),destination:url)
                    } else {Text(featureText("Noch keine Position verfügbar.","No location available yet."))}
                } else {ProgressView()}
                // "Ich kümmere mich": Die auslösende Person und andere Kontakte sehen, dass jemand reagiert.
                if !failed && !state.isEmpty {
                    CaretakerStatusView(incident:state)
                    if state.featureBool("iAmCaring") {
                        Text(featureText("Du hast „Ich kümmere mich“ gemeldet.","You responded “I'm on it”.")).foregroundColor(AppColor.accent)
                    } else {
                        Button(featureText("Ich kümmere mich","I'm on it")) {
                            Task { await api.perform { _ = try await api.call("acknowledgeSafetyAlert",["incidentId":incidentId]) }; retry+=1 }
                        }.buttonStyle(SafetyPrimaryStyle()).disabled(api.busy)
                    }
                }
                Text(featureText("Bei akuter Gefahr 112. RideVerse ersetzt keinen Rettungsdienst.","In an emergency call local emergency services. RideVerse does not replace them.")).font(.caption).foregroundColor(AppColor.textSecondary)
            }.padding(24)}.background(AppColor.background).foregroundColor(AppColor.textPrimary).navigationTitle("RideVerse SOS").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.confirmationAction){Button(featureText("Schließen","Close")){dismiss()}}}
            .task(id:retry) {
                ReceivedSafetyRouter.shared.stop(incidentId)
                while !Task.isCancelled,Auth.auth().currentUser != nil {
                    do {state=try await api.call("getReceivedSafetyAlert",["incidentId":incidentId]);failed=false}
                    catch {state=[:];failed=true;break}
                    try? await Task.sleep(nanoseconds:5_000_000_000)
                }
            }
        }
    }
}
