import SwiftUI

struct LoginView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var showRegister = false

    var body: some View {
        ZStack {
            AppColor.heroGradientDark.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 60)

                    Text("Ridiverse")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(AppColor.brandGradient)

                    Text("E-Scooter, Moped, E-Bike & Simson – eine Community.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.onDarkMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    VStack(spacing: 14) {
                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)
                        RidiverseTextField(label: "Passwort", text: $password, isSecure: true)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 20)

                    if let error = authViewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(AppColor.error)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    RidiversePrimaryButton(
                        title: "Einloggen",
                        isLoading: authViewModel.isLoading,
                        isEnabled: !email.isEmpty && !password.isEmpty
                    ) {
                        Task { await authViewModel.login(email: email, password: password) }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                    Button("Noch kein Konto? Jetzt registrieren") {
                        showRegister = true
                    }
                    .font(.subheadline)
                    .foregroundColor(AppColor.cyan)
                    .padding(.top, 8)

                    Spacer(minLength: 40)
                }
            }
        }
        .sheet(isPresented: $showRegister) {
            RegisterView()
        }
    }
}
