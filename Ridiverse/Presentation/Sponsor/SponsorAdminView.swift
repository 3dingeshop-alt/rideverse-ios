import SwiftUI

/// Zustand und Prüfung der Admin-Eingaben für `setSponsor`. Die Rechte (Admin mit bestätigter E-Mail) prüft der Server.
@MainActor
final class SponsorAdminViewModel: ObservableObject {
    @Published var uid = ""
    @Published var name = ""
    @Published var quotaText = ""
    @Published var linkText = ""
    @Published var removeLink = false
    @Published private(set) var busy = false
    @Published var toast: String?
    @Published var errorToast: String?

    private var trimmedUid: String { uid.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedLink: String { linkText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var canSubmit: Bool { !busy && !trimmedUid.isEmpty }

    /// Legt einen Sponsor an bzw. ändert ihn und schaltet ihn frei.
    func approve() async { await send(enabled: true) }

    /// Sperrt den Sponsor: seine veröffentlichten Videos blendet der Server aus.
    func suspend() async { await send(enabled: false) }

    private func send(enabled: Bool) async {
        guard canSubmit else { return }
        var quota: Int?
        if enabled, !quotaText.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let value = Int(quotaText.trimmingCharacters(in: .whitespaces)), (0...1000).contains(value) else {
                errorToast = featureText("Das Kontingent muss zwischen 0 und 1000 liegen.", "The quota must be between 0 and 1000.")
                return
            }
            quota = value
        }
        var link: String??
        if enabled {
            if removeLink { link = .some(nil) }
            else if !trimmedLink.isEmpty {
                guard SponsorLink.url(trimmedLink) != nil else {
                    errorToast = featureText("Der Link muss mit https:// beginnen (höchstens 300 Zeichen).", "The link must start with https:// (at most 300 characters).")
                    return
                }
                link = .some(trimmedLink)
            }
        }
        busy = true
        defer { busy = false }
        do {
            try await SponsorRepository.shared.setSponsor(
                uid: trimmedUid, enabled: enabled,
                name: trimmedName.isEmpty ? nil : trimmedName,
                quota: quota, linkUrl: link)
            toast = enabled ? featureText("Sponsor gespeichert und freigeschaltet.", "Sponsor saved and approved.")
                            : featureText("Sponsor gesperrt. Seine Videos sind ausgeblendet.", "Sponsor suspended. Their videos are hidden.")
        } catch {
            errorToast = SponsorErrorText.admin(error)
        }
    }
}

/// Admin-Abschnitt „Sponsoren“: Sponsor-Konto per UID anlegen, ändern oder sperren. Nur für Admin-Konten erreichbar.
struct SponsorAdminView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var vm = SponsorAdminViewModel()
    @State private var confirmSuspend = false

    private var isAdmin: Bool { auth.currentUser?.role == .admin }

    var body: some View {
        ZStack {
            RVBackdrop()
            if isAdmin {
                ScrollView {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        Text(featureText(
                            "Freigeschaltete Sponsoren laden Werbevideos hoch. Jedes Video wird vor der Veröffentlichung geprüft und im Feed als „Gesponsert“ gekennzeichnet. Sponsoren erst freischalten, wenn die neuen App-Versionen verbreitet sind.",
                            "Approved sponsors upload ad videos. Every video is reviewed before it is published and labelled “Sponsored” in the feed. Approve sponsors only once the new app versions are widespread."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Konto-ID (UID)", "Account ID (UID)")), text: $vm.uid)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Sponsor-Name (2–60 Zeichen)", "Sponsor name (2–60 characters)")), text: $vm.name, capitalization: .words)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Videos pro Monat (0–1000, leer = unverändert)", "Videos per month (0–1000, empty = unchanged)")), text: $vm.quotaText, keyboardType: .numberPad)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Link (https://…, optional)", "Link (https://…, optional)")), text: $vm.linkText, keyboardType: .URL)
                        Toggle(featureText("Vorhandenen Link entfernen", "Remove existing link"), isOn: $vm.removeLink)
                            .font(.subheadline).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
                        RidiversePrimaryButton(title: LocalizedStringKey(featureText("Speichern und freischalten", "Save and approve")), isLoading: vm.busy, isEnabled: vm.canSubmit) {
                            Task { await vm.approve() }
                        }
                        RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Sponsor sperren", "Suspend sponsor")), isEnabled: vm.canSubmit, isDestructive: true) {
                            confirmSuspend = true
                        }
                    }
                    .padding(RVSpacing.l)
                }
            } else {
                EmptyStateView(message: featureText("Nur für Admins.", "Admins only."), systemImage: "lock")
            }
        }
        .navigationTitle(featureText("Sponsoren", "Sponsors"))
        .navigationBarTitleDisplayMode(.inline)
        .toast($vm.toast)
        .toast($vm.errorToast, isError: true)
        .confirmationDialog(featureText("Sponsor wirklich sperren?", "Really suspend this sponsor?"), isPresented: $confirmSuspend, titleVisibility: .visible) {
            Button(featureText("Sperren", "Suspend"), role: .destructive) { Task { await vm.suspend() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Bereits veröffentlichte Videos werden ausgeblendet.", "Already published videos will be hidden."))
        }
    }
}
