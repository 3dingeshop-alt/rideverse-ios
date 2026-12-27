import SwiftUI

/// Privacy controls for the signed-in user's social graph and incoming chat requests.
struct PrivacySettingsView: View {
    let user: User
    @EnvironmentObject private var auth: AuthViewModel
    @State private var followListVisibility: String
    @State private var chatRequestsPrivacy: String
    @State private var saving: Task<Void, Never>?
    @State private var revision = 0
    /// Zuletzt gespeicherter Stand – dahin geht es bei einem Fehler zurück.
    @State private var savedFollow: String
    @State private var savedChat: String
    @State private var errorMessage: String?
    /// Freiwillige Feedback-/Neuigkeiten-Mails (nil = noch nicht geladen bzw. Server nicht erreichbar).
    @State private var emailUpdates: Bool?
    @State private var showsAdConsent = false

    init(user: User) {
        self.user = user
        _followListVisibility = State(initialValue: user.followListVisibility)
        _chatRequestsPrivacy = State(initialValue: user.chatRequestsPrivacy)
        _savedFollow = State(initialValue: user.followListVisibility)
        _savedChat = State(initialValue: user.chatRequestsPrivacy)
    }

    var body: some View {
        Form {
            Section(featureText("Follower und Gefolgt", "Followers and following")) {
                Picker(featureText("Wer darf die Listen sehen?", "Who can see the lists?"), selection: $followListVisibility) {
                    Text(featureText("Jeder", "Everyone")).tag("EVERYONE")
                    Text(featureText("Meine Follower", "My followers")).tag("FOLLOWERS")
                    Text(featureText("Nur ich", "Only me")).tag("PRIVATE")
                }
                Text(featureText("Die Einstellung gilt für deine Follower- und Gefolgt-Listen.", "Applies to your follower and following lists."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section(featureText("Chat-Anfragen", "Chat requests")) {
                Picker(featureText("Wer darf dir schreiben?", "Who can message you?"), selection: $chatRequestsPrivacy) {
                    Text(featureText("Jeder", "Everyone")).tag("EVERYONE")
                    Text(featureText("Meine Follower", "My followers")).tag("FOLLOWERS")
                    Text(featureText("Niemand", "Nobody")).tag("NOBODY")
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
            if showsAdConsent { AdConsentSection() }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(AppColor.error) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(RVBackdrop())
        .foregroundStyle(AppColor.textPrimary)
        .task { emailUpdates = try? await LegalConsentRepository().load().emailUpdates }
        .task { showsAdConsent = await AdService.shared.privacyOptionsRequired(for: user) }
        .navigationTitle(featureText("Privatsphäre", "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard revision == 0, let current = auth.currentUser, current.uid == user.uid else { return }
            savedFollow = current.followListVisibility
            savedChat = current.chatRequestsPrivacy
            followListVisibility = savedFollow
            chatRequestsPrivacy = savedChat
        }
        .onChange(of: followListVisibility) { _ in save() }
        .onChange(of: chatRequestsPrivacy) { _ in save() }
    }

    @MainActor private func saveEmailUpdates(_ value: Bool) async {
        do { try await LegalConsentRepository().setEmailUpdates(value) }
        catch {
            emailUpdates = !value
            errorMessage = featureText("Die E-Mail-Einstellung konnte nicht gespeichert werden.", "The email setting could not be saved.")
        }
    }

    /// Jede Auswahl gilt sofort und wird im Hintergrund gespeichert.
    private func save() {
        let follow = followListVisibility, chat = chatRequestsPrivacy
        guard follow != savedFollow || chat != savedChat else { return }
        revision += 1
        let mine = revision
        errorMessage = nil
        auth.currentUser?.followListVisibility = follow
        auth.currentUser?.chatRequestsPrivacy = chat
        let previous = saving
        saving = Task { @MainActor in
            await previous?.value
            do {
                try await AuthRepository().updatePrivacySettings(uid: user.uid, followListVisibility: follow, chatRequestsPrivacy: chat)
                savedFollow = follow
                savedChat = chat
            } catch {
                guard mine == revision else { return }
                followListVisibility = savedFollow
                chatRequestsPrivacy = savedChat
                auth.currentUser?.followListVisibility = savedFollow
                auth.currentUser?.chatRequestsPrivacy = savedChat
                errorMessage = featureText("Die Einstellungen konnten nicht gespeichert werden. Bitte prüfe deine Verbindung und versuche es erneut.", "Could not save the settings. Please check your connection and try again.")
            }
        }
    }
}
