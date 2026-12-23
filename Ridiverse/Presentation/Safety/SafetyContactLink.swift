import SwiftUI
import CoreImage.CIFilterBuiltins
import UIKit

/// Verknüpfen von Notfallkontakten per App (Server: `safety-app-contacts.js`).
/// Ein Einladungs-Link (`rideverse://safety-contact?code=…`) oder eine Push öffnet `SafetyContactInboxView`.
@MainActor final class SafetyContactRouter: ObservableObject {
    static let shared = SafetyContactRouter()
    @Published var presented = false
    var code = ""
    func open(code: String = "") { self.code = code; presented = true }
}

/// QR-Code aus Text, ohne Fremdbibliothek.
enum QRCode {
    static func image(_ text: String, size: CGFloat = 600) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: size / output.extent.width, y: size / output.extent.height))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Zeigt den Einmal-Code als QR, Link und Text (24 Stunden gültig).
struct SafetyContactCodeView: View {
    @ObservedObject var vm: SafetyViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""

    private var link: String { "rideverse://safety-contact?code=" + code }
    private var shareText: String {
        featureText("Sei mein Notfallkontakt in RideVerse. Öffne in der App: Karte → SOS einrichten → „Code eingeben“ und füge diesen Code ein: ",
                    "Be my emergency contact in RideVerse. In the app open: Map → Set up SOS → “Enter code” and paste this code: ") + code
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: RVSpacing.l) {
                    Text(featureText("Die Person braucht RideVerse. Sie scannt diesen Code (in RideVerse oder mit der Kamera) und tippt auf „Annehmen“. Ihr seid dann gegenseitig Notfallkontakt.",
                                     "The person needs RideVerse. They scan this code (in RideVerse or with the camera) and tap “Accept”. You then become each other's emergency contact."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    if code.isEmpty {
                        ProgressView().tint(AppColor.accent).frame(height: 240)
                    } else {
                        if let image = QRCode.image(link) {
                            // Weißer Rand, damit die Kamera den Code auch im dunklen Design erkennt.
                            Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                                .frame(width: 220, height: 220).padding(RVSpacing.l)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: RVRadius.m))
                                .accessibilityLabel(featureText("QR-Code für deinen Notfallkontakt", "QR code for your emergency contact"))
                        }
                        Text(code).font(.headline.monospaced()).textSelection(.enabled)
                        ShareLink(item: shareText) { Label(featureText("Code verschicken", "Send code"), systemImage: "square.and.arrow.up") }
                            .buttonStyle(SafetyPrimaryStyle())
                        Text(featureText("Gilt 24 Stunden und nur einmal. Gib ihn nur der Person, der du vertraust.", "Valid for 24 hours and only once. Only give it to someone you trust."))
                            .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    }
                }.padding(RVSpacing.xl)
            }
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle(featureText("Kontakt verknüpfen", "Link contact")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
            .task { await vm.perform { code = try await vm.call("createSafetyContactRequest", ["mutual": true]).featureString("code") } }
            .toast($vm.message)
        }
    }
}

/// Bestätigten Freund als Notfallkontakt anfragen.
struct SafetyFriendPickerView: View {
    @ObservedObject var vm: SafetyViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var friends: [FriendPerson]?

    var body: some View {
        NavigationStack {
            ScrollView {
                // Volle Breite auch beim Laden: sonst ist die Fläche nur so breit wie der Ladekreis (schwarzer Balken).
                VStack(spacing: 0) {
                if let friends {
                    if friends.isEmpty {
                        Text(featureText("Du hast noch keine bestätigten Freunde. Nimm stattdessen den QR-Code.", "You have no confirmed friends yet. Use the QR code instead."))
                            .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center).padding(RVSpacing.xl)
                    } else {
                        RVGroup {
                            ForEach(Array(friends.enumerated()), id: \.element.id) { index, person in
                                if index > 0 { RVDivider() }
                                Button { Task { await ask(person) } } label: {
                                    HStack(spacing: RVSpacing.m) {
                                        AuthorAvatar(avatarUrl: person.avatarUrl, username: person.username, size: 36)
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(person.displayName.isEmpty ? person.username : person.displayName).font(.body).foregroundColor(AppColor.textPrimary)
                                            Text("@" + person.username).font(.caption).foregroundColor(AppColor.textSecondary)
                                        }
                                        Spacer()
                                        Text(featureText("Anfragen", "Ask")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                                    }.padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(vm.busy)
                            }
                        }.padding(.top, RVSpacing.m)
                    }
                } else {
                    ProgressView().tint(AppColor.accent).padding(RVSpacing.xxxl)
                }
                }
                .frame(maxWidth: .infinity)
            }
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle(featureText("Freund auswählen", "Choose a friend")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } } }
            .task {
                do { friends = try await FriendRepository.shared.overview().friends } catch { friends = []; vm.message = error.localizedDescription }
            }
            .toast($vm.message)
        }
    }

    private func ask(_ person: FriendPerson) async {
        var sent = false
        await vm.perform {
            _ = try await vm.call("createSafetyContactRequest", ["uid": person.uid, "mutual": true])
            try await vm.refreshNow()
            sent = true
        }
        if sent { dismiss() }
    }
}

/// Anfragen an mich, Code eingeben und „Ich bin Notfallkontakt für“.
struct SafetyContactInboxView: View {
    var initialCode = ""
    @StateObject private var vm = SafetyViewModel()
    @State private var code = ""
    @State private var codeOwner = ""
    @State private var codeMutual = false
    @State private var mutual = true
    @State private var scanning = false
    @State private var requests: [[String: Any]] = []
    @State private var owners: [[String: Any]] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                ForEach(requests, id: \.featureIdentity) { request in
                    FeatureCard(title: request.featureString("ownerName")) {
                        Text(explanation).font(.subheadline).foregroundColor(AppColor.textSecondary)
                        if request.featureBool("mutual") { mutualToggle }
                        answerButtons(["requestId": request.featureString("id")])
                    }
                }
                Button { scanning = true } label: { Label(featureText("QR-Code scannen", "Scan QR code"), systemImage: "qrcode.viewfinder") }
                    .buttonStyle(SafetyPrimaryStyle())
                FeatureCard(title: featureText("Code eingeben", "Enter code")) {
                    TextField(featureText("Code aus der Einladung", "Code from the invitation"), text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        .onChange(of: code) { _ in codeOwner = "" }
                    if codeOwner.isEmpty {
                        Button(featureText("Code prüfen", "Check code")) { Task { await preview() } }
                            .buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy || code.trimmingCharacters(in: .whitespaces).count < 12)
                    } else {
                        Text(codeOwner + featureText(" möchte dich als Notfallkontakt eintragen.", " wants to add you as an emergency contact.")).font(.headline)
                        Text(explanation).font(.subheadline).foregroundColor(AppColor.textSecondary)
                        if codeMutual { mutualToggle }
                        answerButtons(["code": code.trimmingCharacters(in: .whitespaces)])
                    }
                }
                if !owners.isEmpty {
                    FeatureCard(title: featureText("Du bist Notfallkontakt für", "You are an emergency contact for")) {
                        ForEach(owners.indices, id: \.self) { index in
                            HStack {
                                Text(owners[index].featureString("name"))
                                Spacer()
                                Button(featureText("Austragen", "Leave"), role: .destructive) {
                                    let uid = owners[index].featureString("uid")
                                    Task { await vm.perform { _ = try await vm.call("leaveSafetyContact", ["ownerUid": uid]) }; await load() }
                                }.font(.subheadline)
                            }
                        }
                    }
                }
                FeatureCard(title: featureText("Damit es klingelt", "So your phone rings")) { PushReadinessView() }
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Notfallkontakt sein", "Be an emergency contact")).navigationBarTitleDisplayMode(.inline)
        .task { if code.isEmpty { code = initialCode }; await load(); if !initialCode.isEmpty { await preview() } }
        .refreshable { await load() }
        .sheet(isPresented: $scanning) {
            QRScannerSheet(hint: featureText("Halte die Kamera auf den Code der anderen Person.", "Point the camera at the other person's code.")) { value in
                code = URLComponents(string: value)?.queryItems?.first { $0.name == "code" }?.value ?? value
                Task { await preview() }
            }
        }
        .toast($vm.message)
    }

    private var mutualToggle: some View {
        Toggle(featureText("Die Person auch als meinen Notfallkontakt eintragen", "Also add this person as my emergency contact"), isOn: $mutual)
            .font(.subheadline).tint(AppColor.accent)
    }

    private var explanation: String {
        featureText("Löst die Person ein SOS aus, bekommst du eine dringliche Benachrichtigung mit ihrem Standort.",
                    "If this person triggers SOS you get a time-sensitive notification with their location.")
    }

    private func answerButtons(_ key: [String: Any]) -> some View {
        VStack(spacing: RVSpacing.s) {
            Button(featureText("Annehmen", "Accept")) { Task { await answer(key, accept: true) } }.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy)
            Button(featureText("Ablehnen", "Decline")) { Task { await answer(key, accept: false) } }.frame(maxWidth: .infinity, minHeight: 44).disabled(vm.busy)
        }
    }

    private func preview() async {
        await vm.perform {
            let result = try await vm.call("answerSafetyContactRequest", ["code": code.trimmingCharacters(in: .whitespaces), "preview": true])
            codeOwner = result.featureString("ownerName"); codeMutual = result.featureBool("mutual")
        }
    }

    private func answer(_ key: [String: Any], accept: Bool) async {
        var data = key
        data["accept"] = accept
        data["mutual"] = mutual
        await vm.perform {
            _ = try await vm.call("answerSafetyContactRequest", data)
            code = ""; codeOwner = ""
            vm.message = accept ? featureText("Du bist jetzt Notfallkontakt.", "You are now an emergency contact.") : featureText("Abgelehnt.", "Declined.")
            // Gegenseitig angenommen: Damit ist auch das eigene SOS eingerichtet.
            try? await vm.refreshNow()
        }
        await load()
    }

    private func load() async {
        do {
            let result = try await vm.call("listSafetyContactRequests")
            requests = result.featureRows("requests")
            owners = result.featureRows("owners")
        } catch { vm.message = error.localizedDescription }
    }
}
