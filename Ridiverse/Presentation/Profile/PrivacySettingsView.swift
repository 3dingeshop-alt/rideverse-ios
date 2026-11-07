import SwiftUI

/// Privacy controls for the signed-in user's social graph and incoming chat requests.
struct PrivacySettingsView: View {
    let user: User
    @Environment(\.dismiss) private var dismiss
    @State private var followListVisibility: String
    @State private var chatRequestsPrivacy: String
    @State private var isSaving = false
    @State private var errorMessage: String?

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
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppColor.backgroundDark)
            .foregroundStyle(AppColor.onDark)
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
        .preferredColorScheme(.dark)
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
