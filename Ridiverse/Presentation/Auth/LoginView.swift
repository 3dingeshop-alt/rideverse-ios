import SwiftUI
import UIKit
import AuthenticationServices

struct LoginView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var showRegister = false
    @State private var showForgotPassword = false

    var body: some View {
        ZStack {
            RVBackdrop()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 60)

                        Text("Rideverse")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(AppColor.brandGradient)

                    Text("\(VehicleCategory.categoriesSummary) – eine Community.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    VStack(spacing: 14) {
                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)
                        RidiverseTextField(label: "Passwort", text: $password, isSecure: true)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 20)

                    Button("Passwort vergessen?") {
                        showForgotPassword = true
                    }
                    .font(.footnote)
                    .foregroundColor(AppColor.accent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 24)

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

                    Button {
                        guard let root = UIApplication.shared.connectedScenes
                            .compactMap({ $0 as? UIWindowScene })
                            .flatMap(\.windows)
                            .first(where: \.isKeyWindow)?.rootViewController else {
                            authViewModel.errorMessage = "Anmeldefenster konnte nicht geöffnet werden. Bitte starte die App neu."
                            return
                        }
                        authViewModel.signInWithGoogle(presenting: root.topPresentedViewController)
                    } label: {
                        HStack(spacing: 10) {
                            Text("G")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.blue)
                            Text("Mit Google fortfahren")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.black)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppColor.separator, lineWidth: 1))
                    }
                    .disabled(authViewModel.isLoading)
                    .padding(.horizontal, 24)

                    // Offizieller Apple-Knopf (Vorgabe der Human Interface Guidelines), gleiche Höhe und Rundung wie der Google-Knopf.
                    SignInWithAppleButton(.continue, onRequest: { authViewModel.prepareAppleRequest($0) }, onCompletion: { authViewModel.handleAppleCompletion($0) })
                        .signInWithAppleButtonStyle(.white)
                        .frame(height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .disabled(authViewModel.isLoading)
                        .padding(.horizontal, 24)

                    Button("Noch kein Konto? Jetzt registrieren") {
                        showRegister = true
                    }
                    .font(.subheadline)
                    .foregroundColor(AppColor.accent)
                    .padding(.top, 8)

                    Spacer(minLength: 40)
                }
            }
        }
        .sheet(isPresented: $showRegister) {
            RegisterView()
        }
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordView()
        }
        .sheet(isPresented: $authViewModel.needsGoogleProfileCompletion) {
            GoogleProfileCompletionView()
        }
    }
}

private extension UIViewController {
    var topPresentedViewController: UIViewController {
        presentedViewController?.topPresentedViewController ?? self
    }
}
