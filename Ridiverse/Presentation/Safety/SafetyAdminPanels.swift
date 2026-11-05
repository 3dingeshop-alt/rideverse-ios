import SwiftUI
import UIKit

struct SafetyAdminPanels: View {
    @ObservedObject var vm: SafetyViewModel
    @State private var partnerExpanded = false
    @State private var safetyExpanded = false
    @State private var partners: [[String: Any]] = []
    @State private var name = ""
    @State private var website = ""
    @State private var privacyURL = ""
    @State private var email = ""
    @State private var reviewed = false
    @State private var oneTimeKey: String?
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
            Button(featureText("Geprüfte Partner-Apps / SDK", "Reviewed partner apps / SDK")) {
                partnerExpanded.toggle()
                if partnerExpanded { Task { await vm.perform { partners = try await vm.call("getSafetyPartners").featureRows("partners") } } }
            }
            if partnerExpanded {
                FeatureCard(title:featureText("Partner-App anmelden", "Register partner app")) {
                    Text(featureText("Neue Apps bleiben gesperrt. Schlüssel ausschließlich auf dem Partner-Server speichern, niemals in APK oder IPA.", "New apps stay blocked. Store keys only on the partner server, never in an APK or IPA.")).font(.footnote)
                    Group {
                        TextField(featureText("App-Name", "App name"),text:$name)
                        TextField(featureText("Webseite (HTTPS)", "Website (HTTPS)"),text:$website).keyboardType(.URL)
                        TextField(featureText("Datenschutz-URL (HTTPS)", "Privacy URL (HTTPS)"),text:$privacyURL).keyboardType(.URL)
                        TextField(featureText("Entwickler-E-Mail", "Developer email"),text:$email).keyboardType(.emailAddress)
                    }.textFieldStyle(.roundedBorder).textInputAutocapitalization(.never)
                    Button(featureText("Zur Prüfung anlegen", "Create for review")) { Task { await vm.perform { _ = try await vm.call("registerSafetyPartner",["name":name,"website":website,"privacyUrl":privacyURL,"developerEmail":email]); partners=try await vm.call("getSafetyPartners").featureRows("partners");name="" } } }.disabled(vm.busy || name.isEmpty || !website.hasPrefix("https://") || !privacyURL.hasPrefix("https://") || !email.contains("@"))
                }
                Toggle(featureText("Verhalten, Datenschutz, Einwilligungen und Branding dieser App geprüft", "Reviewed behavior, privacy, consent and branding for this app"),isOn:$reviewed)
                ForEach(partners,id:\.featureIdentity) { partner in
                    FeatureCard(title:partner.featureString("name")) {
                        Text("\(partner.featureString("id")) · \(featureStatus(partner.featureString("status")))").font(.caption)
                        Text(partner.featureString("website")).font(.caption)
                        Button(featureText("Freischalten / Schlüssel erneuern", "Approve / rotate key")) { Task { await vm.perform { let response=try await vm.call("reviewSafetyPartner",["partnerId":partner.featureString("id"),"action":"approve","reviewAccepted":reviewed]);oneTimeKey=response.featureString("partnerId")+"\n"+response.featureString("apiKey");partners=try await vm.call("getSafetyPartners").featureRows("partners");reviewed=false } } }.disabled(vm.busy || !reviewed)
                        Button(featureText("Zugang sofort sperren", "Revoke access now"),role:.destructive) { Task { await vm.perform { _=try await vm.call("reviewSafetyPartner",["partnerId":partner.featureString("id"),"action":"revoke"]);partners=try await vm.call("getSafetyPartners").featureRows("partners") } } }.disabled(vm.busy)
                    }
                }
            }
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
        }.alert(featureText("Nur einmal angezeigter Server-Schlüssel", "Server key shown once"),isPresented:Binding(get:{oneTimeKey != nil},set:{if !$0 {oneTimeKey=nil}})) {
            Button(featureText("Lokal kopieren und schließen", "Copy locally and close")) { if let key=oneTimeKey { UIPasteboard.general.setItems([["public.utf8-plain-text":key]],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)]) };oneTimeKey=nil }
            Button(featureText("Schließen", "Close"),role:.cancel) { oneTimeKey=nil }
        } message: { Text(oneTimeKey ?? "") }
    }
}
