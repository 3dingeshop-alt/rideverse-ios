import SwiftUI
import FirebaseAuth
import UIKit

@MainActor final class ReceivedSafetyRouter:ObservableObject {
    static let shared=ReceivedSafetyRouter()
    @Published var incidentId:String?
    private var ended:Set<String>=[]
    func open(_ id:String){guard id.range(of:"^[A-Za-z0-9]{10,40}$",options:.regularExpression) != nil else{return};incidentId=id}
    func ring(_ id:String,until:Double){
        guard let uid=Auth.auth().currentUser?.uid,id.range(of:"^[A-Za-z0-9]{10,40}$",options:.regularExpression) != nil else{return}
        let key="sos-seen-\(uid)-\(id)",seconds=until/1000-Date().timeIntervalSince1970
        guard seconds>0,seconds<=185,!UserDefaults.standard.bool(forKey:key),!UserDefaults.standard.bool(forKey:"sos-ended-\(uid)-\(id)") else{return}
        UserDefaults.standard.set(true,forKey:key);incidentId=id
        CountdownAudio.shared.start(key:id,seconds:seconds)
    }
    func stop(_ id:String){
        if let uid=Auth.auth().currentUser?.uid{UserDefaults.standard.set(true,forKey:"sos-ended-\(uid)-\(id)")}
        CountdownAudio.shared.stop(key:id)
    }
}
struct ReceivedSafetyAlertView:View {
    let incidentId:String
    @State private var state:[String:Any]=[:]
    @State private var failed=false
    @State private var retry=0
    @State private var muted=false
    @StateObject private var api=SafetyViewModel()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {VStack(alignment:.leading,spacing:20) {
                Text(state.featureString("displayName")).font(.largeTitle.bold())
                if !state.isEmpty {Text(state.featureString("trigger") == "POSSIBLE_FALL" ? featureText("Möglicher Sturz erkannt","Possible fall detected") : featureText("SOS manuell ausgelöst","SOS triggered manually")).font(.headline)}
                Button(muted ? featureText("Alarm auf diesem Handy stumm","Alarm muted on this phone") : featureText("Ton, Vibration und Blitz ausschalten","Mute sound, vibration and flash")){ReceivedSafetyRouter.shared.stop(incidentId);muted=true}.buttonStyle(SafetyPrimaryStyle()).disabled(muted)
                if failed {
                    Text(featureText("Die Meldung ist beendet, nicht freigegeben oder gerade nicht erreichbar.","This alert has ended, is not shared with you, or cannot be reached."))
                    Button(featureText("Erneut prüfen","Try again")){retry+=1}
                }
                if !failed && state.featureBool("pending") {
                    Text(featureText("SOS-Countdown läuft. Die Person kann noch abbrechen.","SOS countdown in progress. The person can still cancel."))
                }
                if !failed && !state.isEmpty {
                    let point=state.featureRecord("location")
                    if let lat=point["latitude"] as? Double,let lon=point["longitude"] as? Double,(-90...90).contains(lat),(-180...180).contains(lon),let url=URL(string:"https://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=d") {
                        Text(featureText("Letzter gemeldeter Standort","Last reported location"))
                        SafetyAlertMap(latitude:lat,longitude:lon)
                        Text(String(format:"%.5f, %.5f",lat,lon)).font(.caption.monospaced())
                        Button(featureText("Navigation zum Kontakt starten","Start navigation to contact")){ReceivedSafetyRouter.shared.stop(incidentId);muted=true;UIApplication.shared.open(url)}.buttonStyle(SafetyPrimaryStyle())
                    } else {Text(featureText("Noch keine Position verfügbar.","No location available yet."))}
                } else if !failed {ProgressView()}
                // "Ich kümmere mich": Die auslösende Person und andere Kontakte sehen, dass jemand reagiert.
                if !failed && !state.isEmpty {
                    CaretakerStatusView(incident:state)
                    if state.featureBool("iAmCaring") {
                        Text(featureText("Du hast „Ich kümmere mich“ gemeldet.","You responded “I'm on it”.")).foregroundColor(AppColor.accent)
                    } else {
                        Button(featureText("Ich kümmere mich","I'm on it")) {
                            ReceivedSafetyRouter.shared.stop(incidentId);muted=true
                            Task { await api.perform { _ = try await api.call("acknowledgeSafetyAlert",["incidentId":incidentId]) }; retry+=1 }
                        }.buttonStyle(SafetyPrimaryStyle()).disabled(api.busy)
                    }
                }
                Text(featureText("Bei akuter Gefahr 112. RideVerse ersetzt keinen Rettungsdienst.","In an emergency call local emergency services. RideVerse does not replace them.")).font(.caption).foregroundColor(AppColor.textSecondary)
            }.padding(24)}.background(AppColor.background).foregroundColor(AppColor.textPrimary).navigationTitle("RideVerse SOS").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.confirmationAction){Button(featureText("Schließen","Close")){ReceivedSafetyRouter.shared.stop(incidentId);dismiss()}}}
            .task(id:retry) {
                while !Task.isCancelled,Auth.auth().currentUser != nil {
                    if UIApplication.shared.applicationState != .active {try? await Task.sleep(nanoseconds:5_000_000_000);continue}
                    do {state=try await api.call("getReceivedSafetyAlert",["incidentId":incidentId]);failed=false}
                    catch {state=[:];failed=true;break}
                    try? await Task.sleep(nanoseconds:state.featureBool("pending") ? 5_000_000_000 : 15_000_000_000)
                }
            }
        }
    }
}
