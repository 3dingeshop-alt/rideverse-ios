import SwiftUI

struct SafetyAdminPanels: View {
    @ObservedObject var vm: SafetyViewModel
    @State private var safetyExpanded = false
    @State private var servicePrivacyURL = ""
    @State private var serviceTermsURL = ""
    @State private var enabled = false
    @State private var automatic = false
    @State private var devices = false
    @State private var privacy = false
    @State private var stores = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(featureText("Community-Suchindex aufbauen", "Build community search index")) { Task { await vm.rebuildSearch() } }.disabled(vm.busy)
            Button(featureText("Freischaltung Sicherheitsbereich", "Safety feature enablement")) {
                safetyExpanded.toggle()
                if safetyExpanded { Task { await vm.perform { let data=try await vm.call("getSafetyAdminSettings").featureRecord("settings");enabled=data.featureBool("enabled");automatic=data.featureBool("autoDetectionEnabled");devices=data.featureBool("deviceTestsAccepted");privacy=data.featureBool("privacyReviewAccepted");stores=data.featureBool("storeReviewAccepted");servicePrivacyURL=data.featureString("privacyUrl");serviceTermsURL=data.featureString("termsUrl") } } }
            }
            if safetyExpanded {
                FeatureCard(title:featureText("Vor Freischaltung prüfen", "Review before enabling")) {
                    TextField(featureText("Datenschutz-URL auf cellystudio.de", "Privacy URL on cellystudio.de"),text:$servicePrivacyURL).textFieldStyle(.roundedBorder)
                    TextField(featureText("Vertragsbedingungen-URL auf cellystudio.de", "Terms URL on cellystudio.de"),text:$serviceTermsURL).textFieldStyle(.roundedBorder)
                    Toggle(featureText("Tests auf echten Android- und iOS-Geräten abgeschlossen", "Physical Android and iOS device tests completed"),isOn:$devices)
                    Toggle(featureText("Datenschutz, Minderjährige und Vertragsbedingungen geprüft", "Privacy, minors and contractual terms reviewed"),isOn:$privacy)
                    Toggle(featureText("Store-Vorgaben und Standortnutzung geprüft", "Store requirements and location use reviewed"),isOn:$stores)
                    Toggle(featureText("Privaten Sicherheitsbereich freischalten", "Enable private safety features"),isOn:$enabled)
                    Toggle(featureText("Experimentelle automatische Erkennung freischalten", "Enable experimental automatic detection"),isOn:$automatic)
                    Button(featureText("Freigabe speichern", "Save enablement")) { Task { await vm.perform { _=try await vm.call("saveSafetyAdminSettings",["privacyUrl":servicePrivacyURL,"termsUrl":serviceTermsURL,"enabled":enabled,"autoDetectionEnabled":automatic,"deviceTestsAccepted":devices,"privacyReviewAccepted":privacy,"storeReviewAccepted":stores]);vm.message=featureText("Sicherheitsfreigabe gespeichert.", "Safety settings saved.") } } }.disabled(vm.busy)
                }
            }
        }
    }
}
