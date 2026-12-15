import SwiftUI
import FirebaseAuth

/// Konto → „Passwort ändern“. Das aktuelle Passwort wird im Formular mit abgefragt und im Hintergrund bestätigt,
/// deshalb muss man sich weder ab- noch neu anmelden. Nur für Konten mit E-Mail und Passwort (bei Google/Apple gibt es keins).
struct ChangePasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var next = ""
    @State private var repeated = ""
    @State private var busy = false
    @State private var message: String?
    @State private var done = false

    private var canSubmit: Bool { !current.isEmpty && next.count >= 6 && next == repeated && next != current && !busy }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Gib dein aktuelles Passwort und das neue Passwort ein. Du bleibst angemeldet.",
                                 "Enter your current password and the new one. You stay signed in."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                field(featureText("Aktuelles Passwort", "Current password"), $current)
                field(featureText("Neues Passwort (mindestens 6 Zeichen)", "New password (at least 6 characters)"), $next)
                field(featureText("Neues Passwort wiederholen", "Repeat new password"), $repeated)
                if !repeated.isEmpty && next != repeated {
                    Text(featureText("Die neuen Passwörter stimmen nicht überein.", "The new passwords do not match."))
                        .font(.footnote).foregroundColor(AppColor.error)
                }
                if let message { Text(message).font(.footnote).foregroundColor(done ? AppColor.accent : AppColor.error) }
                Button { Task { await submit() } } label: {
                    Group { if busy { ProgressView().tint(AppColor.onBrand) } else { Text(featureText("Passwort ändern", "Change password")) } }
                        .font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(canSubmit ? AppColor.pulse : AppColor.pulse.opacity(0.4), in: Capsule())
                }
                .disabled(!canSubmit)
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Passwort ändern", "Change password"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never)
            .foregroundColor(AppColor.textPrimary)
            .padding(RVSpacing.m)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    private func submit() async {
        guard let user = Auth.auth().currentUser, let email = user.email else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: current))
            try await user.updatePassword(to: next)
            done = true
            message = featureText("Dein Passwort wurde geändert.", "Your password was changed.")
            current = ""; next = ""; repeated = ""
        } catch {
            done = false
            let code = AuthErrorCode.Code(rawValue: (error as NSError).code)
            switch code {
            case .wrongPassword, .invalidCredential: message = featureText("Das aktuelle Passwort stimmt nicht.", "The current password is wrong.")
            case .weakPassword: message = featureText("Das neue Passwort ist zu schwach.", "The new password is too weak.")
            case .tooManyRequests: message = featureText("Zu viele Versuche. Bitte warte einen Moment.", "Too many attempts. Please wait a moment.")
            case .networkError: message = featureText("Keine Verbindung. Prüfe dein Netz.", "No connection. Check your network.")
            default: message = featureText("Das hat nicht geklappt. Versuche es später noch einmal.", "That did not work. Please try again later.")
            }
        }
    }
}

enum PasswordAccount {
    /// Konto mit E-Mail und Passwort (nicht nur Google/Apple) – nur dann gibt es ein Passwort zu ändern.
    static var exists: Bool {
        Auth.auth().currentUser?.providerData.contains { $0.providerID == "password" } == true
    }
}
