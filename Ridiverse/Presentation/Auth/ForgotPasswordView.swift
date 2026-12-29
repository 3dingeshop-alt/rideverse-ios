import SwiftUI

/// "Passwort vergessen": schickt immer die gleiche Bestätigung, egal ob die E-Mail-Adresse
/// registriert ist (verrät serverseitig nichts über die Existenz eines Kontos).
struct ForgotPasswordView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    private var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Gleiche Prüfung wie auf dem Server; dort würde eine vertippte Adresse still verworfen.
    private var looksLikeEmail: Bool { address.count <= 254 && address.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Gib deine E-Mail-Adresse ein. Falls dazu ein Konto existiert, schicken wir dir einen Link zum Zurücksetzen.")
                            .font(.subheadline)
                            .foregroundColor(AppColor.textSecondary)

                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)

                        if let message = authViewModel.passwordResetMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundColor(authViewModel.passwordResetFailed ? AppColor.error : AppColor.accent)
                            if !authViewModel.passwordResetFailed {
                                Text(featureText("Nichts angekommen? Schau im Spam-Ordner nach. Für dieselbe Adresse verschicken wir höchstens alle 15 Minuten eine neue E-Mail.",
                                                 "Nothing arrived? Check your spam folder. We send a new email to the same address at most every 15 minutes."))
                                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                            }
                        }

                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let wait = AuthViewModel.passwordResetWait(at: context.date)
                            RidiversePrimaryButton(
                                title: wait > 0 ? LocalizedStringKey(featureText("Erneut senden in \(wait) s", "Send again in \(wait) s")) : "Link senden",
                                isLoading: authViewModel.isSendingPasswordReset,
                                isEnabled: wait == 0 && looksLikeEmail
                            ) {
                                Task { await authViewModel.sendPasswordReset(email: address) }
                            }
                        }

                        Text(featureText("Du meldest dich mit Google oder Apple an? Dann hast du bei RideVerse kein Passwort. Tippe beim Anmelden einfach wieder auf Google oder Apple.",
                                         "Do you sign in with Google or Apple? Then you have no RideVerse password. Just tap Google or Apple again when signing in."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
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
