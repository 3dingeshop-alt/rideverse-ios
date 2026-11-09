import SwiftUI

/// Zwischenstopp nach Login/Registrierung mit einem Passwort-Konto, solange die E-Mail-Adresse
/// noch nicht bestätigt ist. Google-Konten sind immer schon verifiziert und sehen diesen Screen
/// nie (siehe AuthViewModel.needsEmailVerification / RootView).
struct EmailVerificationView: View {
    @EnvironmentObject var authViewModel: AuthViewModel

    var body: some View {
        ZStack {
            AppColor.heroGradient.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 60)

                    Text("Bestätige deine E-Mail")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(AppColor.brandGradient)
                        .multilineTextAlignment(.center)

                    Text("Wir haben eine Bestätigungs-E-Mail an \(authViewModel.repository.currentUserEmail ?? "") geschickt. Bitte öffne den Link darin, um dein Konto zu aktivieren.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    if let message = authViewModel.verificationMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(AppColor.accent)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    RidiversePrimaryButton(
                        title: "Ich habe bestätigt – weiter",
                        isLoading: authViewModel.isLoading
                    ) {
                        Task { await authViewModel.checkEmailVerifiedAndContinue() }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                    Button("E-Mail erneut senden") {
                        Task { await authViewModel.resendVerificationEmail() }
                    }
                    .font(.subheadline)
                    .foregroundColor(AppColor.accent)

                    Button("Abmelden") {
                        authViewModel.logoutFromVerificationGate()
                    }
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.top, 4)

                    Spacer(minLength: 40)
                }
            }
        }
    }
}
