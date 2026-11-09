import SwiftUI
import FirebaseFunctions

/// Ein Antrag aus safetyPartners (über getSafetyPartners, ohne geheime Schlüsselfelder).
struct PartnerApplication: Identifiable {
    let raw: [String: Any]
    var id: String { raw["id"] as? String ?? "" }
    var name: String { raw["name"] as? String ?? "" }
    var developerName: String { raw["developerName"] as? String ?? "" }
    var developerEmail: String { raw["developerEmail"] as? String ?? "" }
    var website: String { raw["website"] as? String ?? "" }
    var privacyUrl: String { raw["privacyUrl"] as? String ?? "" }
    var videoUrl: String { raw["reviewVideoUrl"] as? String ?? "" }
    var description: String { raw["description"] as? String ?? "" }
    var status: String { raw["status"] as? String ?? "PENDING" }
    var websiteApplication: Bool { raw["websiteApplication"] as? Bool == true }
    var emailVerified: Bool { ((raw["emailVerifiedAt"] as? NSNumber)?.int64Value ?? 0) > 0 }
    var submittedAt: Int64 { ((raw["submittedAt"] ?? raw["createdAt"]) as? NSNumber)?.int64Value ?? 0 }
    var accessEmailState: String? { raw["accessEmailState"] as? String }
    var platforms: [String] { raw["platforms"] as? [String] ?? [] }
    /// YouTube-Video-ID aus der normalisierten Adresse https://www.youtube.com/watch?v=ID.
    var videoId: String? { URLComponents(string: videoUrl)?.queryItems?.first(where: { $0.name == "v" })?.value }
}

@MainActor
final class PartnerApplicationsModel: ObservableObject {
    @Published var partners: [PartnerApplication] = []
    @Published var busy = false
    @Published var error: String?
    @Published var info: String?
    @Published var oneTimeKey: String?
    private let functions = Functions.functions(region: "europe-west3")

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func load() async {
        busy = true; defer { busy = false }
        do {
            partners = (try await call("getSafetyPartners")["partners"] as? [[String: Any]] ?? []).map { PartnerApplication(raw: $0) }
        } catch { self.error = error.localizedDescription }
    }

    func review(_ partner: PartnerApplication, action: String) async {
        busy = true; error = nil; info = nil
        do {
            var data: [String: Any] = ["partnerId": partner.id, "action": action]
            if action == "approve" { data["reviewAccepted"] = true; data["deliveryOnly"] = true }
            let result = try await call("reviewSafetyPartner", data)
            if let key = result["apiKey"] as? String { oneTimeKey = partner.id + "\n" + key }
            switch action {
            case "approve": info = partner.websiteApplication ? featureText("Freigegeben. Der Abruflink geht per E-Mail an den Entwickler.", "Approved. The retrieval link is emailed to the developer.") : featureText("Freigegeben.", "Approved.")
            case "reject": info = featureText("Antrag abgelehnt.", "Application declined.")
            default: info = featureText("Zugang gesperrt.", "Access revoked.")
            }
        } catch { self.error = error.localizedDescription }
        busy = false
        await load()
    }

    func resendMail(_ partner: PartnerApplication) async {
        busy = true; error = nil; info = nil
        do {
            _ = try await call("reissueSafetyPartnerAccessEmail", ["partnerId": partner.id])
            info = featureText("Neuer Abruflink wird per E-Mail an den Entwickler gesendet.", "A new retrieval link is being emailed to the developer.")
        } catch { self.error = error.localizedDescription }
        busy = false
        await load()
    }
}

/// Admin: Anträge von Drittanbieter-Apps auf API-Zugriff (inkl. YouTube-Testvideo) direkt in der
/// App prüfen, freigeben, ablehnen oder sperren. Nur das Inhaber-Konto darf das (serverseitig).
struct PartnerApplicationsView: View {
    enum Filter: Hashable { case open, approved, closed }
    @StateObject private var vm = PartnerApplicationsModel()
    @State private var filter: Filter = .open
    @State private var confirm: (PartnerApplication, String)?
    @State private var reviewed: Set<String> = []
    @Environment(\.openURL) private var openURL

    private var visible: [PartnerApplication] {
        vm.partners.filter {
            switch filter {
            case .open: return $0.status == "PENDING"
            case .approved: return $0.status == "APPROVED"
            case .closed: return $0.status == "REJECTED" || $0.status == "REVOKED"
            }
        }
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $filter) {
                        Text(featureText("Offen", "Open")).tag(Filter.open)
                        Text(featureText("Freigegeben", "Approved")).tag(Filter.approved)
                        Text(featureText("Abgelehnt", "Declined")).tag(Filter.closed)
                    }
                    .pickerStyle(.segmented)
                    if vm.busy { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
                    if let error = vm.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                    if let info = vm.info { Text(info).font(.footnote).foregroundColor(AppColor.accent) }
                    if !vm.busy && visible.isEmpty {
                        Text(featureText("Keine Anträge in dieser Ansicht.", "No applications in this view.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    ForEach(visible) { card($0) }
                }
                .padding(20)
            }
            .refreshable { await vm.load() }
        }
        .navigationTitle(featureText("API-Anträge", "API applications"))
        .navigationBarTitleDisplayMode(.inline)
        .rideverseAppearance()
        .task { await vm.load() }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            if let pending = confirm {
                let (partner, action) = pending
                Button(action == "approve" ? featureText("Freigeben", "Approve") : action == "reject" ? featureText("Ablehnen", "Decline") : featureText("Zugang sperren", "Revoke access"),
                       role: action == "approve" ? nil : .destructive) {
                    confirm = nil
                    Task { await vm.review(partner, action: action) }
                }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { confirm = nil }
        } message: {
            Text(confirmMessage)
        }
        .alert(featureText("Schlüssel einmalig anzeigen", "One-time key"), isPresented: Binding(get: { vm.oneTimeKey != nil }, set: { if !$0 { vm.oneTimeKey = nil } })) {
            Button(featureText("Kopieren", "Copy")) { UIPasteboard.general.string = vm.oneTimeKey; vm.oneTimeKey = nil }
            Button("OK", role: .cancel) { vm.oneTimeKey = nil }
        } message: {
            Text((vm.oneTimeKey ?? "") + "\n\n" + featureText("Nur auf dem Server des Partners speichern, niemals in einer App.", "Store only on the partner's server, never inside an app."))
        }
    }

    private var confirmTitle: String {
        guard let pending = confirm else { return "" }
        let (partner, action) = pending
        switch action {
        case "approve": return String(format: featureText("„%@“ freigeben?", "Approve “%@”?"), partner.name)
        case "reject": return String(format: featureText("„%@“ ablehnen?", "Decline “%@”?"), partner.name)
        default: return String(format: featureText("Zugang von „%@“ sperren?", "Revoke access for “%@”?"), partner.name)
        }
    }

    private var confirmMessage: String {
        guard let pending = confirm else { return "" }
        let (partner, action) = pending
        switch action {
        case "approve":
            return partner.websiteApplication
                ? String(format: featureText("Der Server-Schlüssel wird über einen einmaligen, 72 Stunden gültigen Link an %@ gesendet.", "The server key is sent to %@ via a one-time link valid for 72 hours."), partner.developerEmail)
                : featureText("Der Schlüssel wird einmalig hier angezeigt.", "The key is shown here once.")
        case "reject": return featureText("Der Antrag wird nach 90 Tagen gelöscht.", "The application is deleted after 90 days.")
        default: return featureText("Alle Anfragen dieser App werden sofort abgewiesen.", "All requests from this app are refused immediately.")
        }
    }

    @ViewBuilder
    private func card(_ partner: PartnerApplication) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(partner.name).font(.headline).foregroundColor(AppColor.textPrimary)
            Text([partner.developerName, partner.developerEmail].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if partner.submittedAt > 0 {
                Text(featureText("Eingereicht: ", "Submitted: ") + Date(timeIntervalSince1970: Double(partner.submittedAt) / 1000).formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }
            if !partner.platforms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(partner.platforms, id: \.self) { RidiverseChip(title: $0, onDark: false) }
                        if partner.emailVerified { RidiverseChip(title: featureText("E-Mail bestätigt", "Email verified"), isSelected: true) }
                    }
                }
            }
            if let url = URL(string: partner.videoUrl), !partner.videoUrl.isEmpty {
                Button { openURL(url) } label: {
                    ZStack {
                        Color.black
                        if let id = partner.videoId, let thumb = URL(string: "https://img.youtube.com/vi/\(id)/hqdefault.jpg") {
                            AsyncImage(url: thumb) { image in image.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.black }
                        }
                        Image(systemName: "play.fill").font(.title).foregroundColor(.white)
                            .frame(width: 56, height: 56).background(Color.black.opacity(0.6), in: Circle())
                    }
                    .aspectRatio(16/9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                Link(featureText("Testvideo auf YouTube öffnen", "Open test video on YouTube"), destination: url)
                    .font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
            } else {
                Text(featureText("Kein Testvideo hinterlegt.", "No test video provided.")).font(.footnote).foregroundColor(AppColor.error)
            }
            if !partner.description.isEmpty {
                Text(featureText("Geplante Integration", "Planned integration")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text(partner.description).font(.subheadline).foregroundColor(AppColor.textPrimary)
            }
            HStack(spacing: 16) {
                if let url = URL(string: partner.website), !partner.website.isEmpty { Link(featureText("Webseite", "Website"), destination: url) }
                if let url = URL(string: partner.privacyUrl), !partner.privacyUrl.isEmpty { Link(featureText("Datenschutz", "Privacy policy"), destination: url) }
            }
            .font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)

            switch partner.status {
            case "PENDING":
                Toggle(featureText("Testvideo, Datenschutz und Branding geprüft", "Test video, privacy policy and branding reviewed"), isOn: Binding(
                    get: { reviewed.contains(partner.id) },
                    set: { if $0 { reviewed.insert(partner.id) } else { reviewed.remove(partner.id) } }
                ))
                .font(.footnote).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Freigeben", "Approve")),
                                       isEnabled: !vm.busy && reviewed.contains(partner.id) && (!partner.websiteApplication || (partner.emailVerified && !partner.videoUrl.isEmpty))) {
                    confirm = (partner, "approve")
                }
                if partner.websiteApplication {
                    RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Ablehnen", "Decline")), isEnabled: !vm.busy, isDestructive: true) {
                        confirm = (partner, "reject")
                    }
                }
            case "APPROVED":
                if let state = partner.accessEmailState {
                    Text(state == "SENT" ? featureText("Abruflink wurde per E-Mail versendet.", "Retrieval link was emailed.") : featureText("Abruflink wird versendet …", "Retrieval link is being sent …"))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
                if partner.websiteApplication {
                    RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Abruflink erneut senden", "Send retrieval link again")), isEnabled: !vm.busy) {
                        Task { await vm.resendMail(partner) }
                    }
                }
                RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Zugang sperren", "Revoke access")), isEnabled: !vm.busy, isDestructive: true) {
                    confirm = (partner, "revoke")
                }
            default:
                Text(partner.status == "REVOKED" ? featureText("Zugang gesperrt.", "Access revoked.") : featureText("Antrag abgelehnt.", "Application declined."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
