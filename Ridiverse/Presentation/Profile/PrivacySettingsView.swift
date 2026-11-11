import SwiftUI

/// Privacy controls for the signed-in user's social graph and incoming chat requests.
struct PrivacySettingsView: View {
    let user: User
    @Environment(\.dismiss) private var dismiss
    @State private var followListVisibility: String
    @State private var chatRequestsPrivacy: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Freiwillige Feedback-/Neuigkeiten-Mails (nil = noch nicht geladen bzw. Server nicht erreichbar).
    @State private var emailUpdates: Bool?

    init(user: User) {
        self.user = user
        _followListVisibility = State(initialValue: user.followListVisibility)
        _chatRequestsPrivacy = State(initialValue: user.chatRequestsPrivacy)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Follower und Gefolgt") {
                    Picker("Wer darf die Listen sehen?", selection: $followListVisibility) {
                        Text("Jeder").tag("EVERYONE")
                        Text("Meine Follower").tag("FOLLOWERS")
                        Text("Nur ich").tag("PRIVATE")
                    }
                    Text("Die Einstellung gilt für deine Follower- und Gefolgt-Listen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Chat-Anfragen") {
                    Picker("Wer darf dir schreiben?", selection: $chatRequestsPrivacy) {
                        Text("Jeder").tag("EVERYONE")
                        Text("Meine Follower").tag("FOLLOWERS")
                        Text("Niemand").tag("NOBODY")
                    }
                }
                if let enabled = emailUpdates {
                    Section {
                        Toggle(featureText("Feedback-Umfragen und Neuigkeiten", "Feedback surveys and news"), isOn: Binding(
                            get: { enabled },
                            set: { value in emailUpdates = value; Task { await saveEmailUpdates(value) } }
                        ))
                        .tint(AppColor.accent)
                        Text(featureText("Freiwillig. Wichtige E-Mails zu Konto, Sicherheit und SOS bekommst du immer.", "Optional. You always receive important emails about your account, security and SOS."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } header: { Text(featureText("E-Mails", "Emails")) }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(AppColor.error) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppColor.background)
            .foregroundStyle(AppColor.textPrimary)
            .task { emailUpdates = try? await LegalConsentRepository().load().emailUpdates }
            .navigationTitle("Privatsphäre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey(isSaving ? "Speichert …" : "Sichern")) {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .rideverseAppearance()
    }

    @MainActor private func saveEmailUpdates(_ value: Bool) async {
        do { try await LegalConsentRepository().setEmailUpdates(value) }
        catch {
            emailUpdates = !value
            errorMessage = featureText("Die E-Mail-Einstellung konnte nicht gespeichert werden.", "The email setting could not be saved.")
        }
    }

    @MainActor private func save() async {
        isSaving = true
        errorMessage = nil
        do {
            try await AuthRepository().updatePrivacySettings(
                uid: user.uid,
                followListVisibility: followListVisibility,
                chatRequestsPrivacy: chatRequestsPrivacy
            )
            dismiss()
        } catch {
            errorMessage = NSLocalizedString("Die Einstellungen konnten nicht gespeichert werden. Bitte prüfe deine Verbindung und versuche es erneut.", comment: "")
        }
        isSaving = false
    }
}
