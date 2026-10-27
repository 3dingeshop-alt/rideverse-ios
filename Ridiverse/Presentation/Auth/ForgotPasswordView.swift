import SwiftUI

/// "Passwort vergessen": schickt immer die gleiche Bestätigung, egal ob die E-Mail-Adresse
/// registriert ist (verrät serverseitig nichts über die Existenz eines Kontos).
struct ForgotPasswordView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Gib deine E-Mail-Adresse ein. Falls dazu ein Konto existiert, schicken wir dir einen Link zum Zurücksetzen.")
                            .font(.subheadline)
                            .foregroundColor(AppColor.onDarkMuted)

                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)

                        if let message = authViewModel.passwordResetMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundColor(AppColor.cyan)
                        }

                        RidiversePrimaryButton(
                            title: "Link senden",
                            isEnabled: !email.isEmpty
                        ) {
                            Task { await authViewModel.sendPasswordReset(email: email.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Passwort vergessen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .onDisappear { authViewModel.passwordResetMessage = nil }
    }
}
