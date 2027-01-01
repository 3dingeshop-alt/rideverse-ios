import SwiftUI
import UIKit
import AuthenticationServices

struct LoginView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var email = ""
    @State private var password = ""
    @State private var showRegister = false
    @State private var showForgotPassword = false
    @State private var showEmailFields = false
    /// Zustimmung bleibt auf dem Gerät gemerkt, damit sie beim erneuten Anmelden nicht wieder angehakt werden muss.
    @AppStorage("legal.loginAccepted") private var acceptedTerms = false

    private var canSignIn: Bool { acceptedTerms && !authViewModel.isLoading }

    var body: some View {
        ZStack {
            RVBackdrop()
            ScrollView {
                VStack(spacing: 20) {
                    Spacer(minLength: 40)

                    Image("SplashMark").resizable().scaledToFit().frame(width: 96, height: 96)
                        .padding(22)
                        .background(Circle().fill(AppColor.surface))
                        .overlay(Circle().stroke(AppColor.brandGradient, lineWidth: 2))
                        .accessibilityHidden(true)

                    Text("Rideverse")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(AppColor.brandGradient)

                    Text("\(VehicleCategory.categoriesSummary) – eine Community.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    TermsAcceptanceRow(accepted: $acceptedTerms)
                        .padding(.horizontal, 24)
                        .padding(.top, 20)

                    if let error = authViewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundColor(AppColor.error)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    // Apple steht an erster Stelle (Richtlinie 4.8). Offizieller Apple-Knopf, gleiche Höhe und Rundung wie die anderen.
                    SignInWithAppleButton(.continue, onRequest: { authViewModel.prepareAppleRequest($0) }, onCompletion: { authViewModel.handleAppleCompletion($0) })
                        .signInWithAppleButtonStyle(.white)
                        .frame(height: 50)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .disabled(!canSignIn)
                        .opacity(acceptedTerms ? 1 : 0.45)
                        .padding(.horizontal, 24)

                    Button {
                        guard let root = UIApplication.shared.connectedScenes
                            .compactMap({ $0 as? UIWindowScene })
                            .flatMap(\.windows)
                            .first(where: \.isKeyWindow)?.rootViewController else {
                            authViewModel.errorMessage = featureText("Anmeldefenster konnte nicht geöffnet werden. Bitte starte die App neu.", "The sign-in window could not be opened. Please restart the app.")
                            return
                        }
                        authViewModel.signInWithGoogle(presenting: root.topPresentedViewController)
                    } label: {
                        HStack(spacing: 10) {
                            Text("G")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.blue)
                            Text(featureText("Mit Google fortfahren", "Continue with Google"))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.black)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppColor.separator, lineWidth: 1))
                    }
                    .disabled(!canSignIn)
                    .opacity(acceptedTerms ? 1 : 0.45)
                    .padding(.horizontal, 24)

                    if showEmailFields {
                        emailFields
                    } else {
                        Button {
                            withAnimation(RVMotion.settle) { showEmailFields = true }
                        } label: {
                            Label(featureText("Mit E-Mail fortfahren", "Continue with email"), systemImage: "envelope")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(AppColor.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .disabled(!canSignIn)
                        .opacity(acceptedTerms ? 1 : 0.45)
                        .padding(.horizontal, 24)
                    }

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
        .sheet(isPresented: $authViewModel.needsProfileCompletion) {
            GoogleProfileCompletionView()
        }
    }

    private var emailFields: some View {
        VStack(spacing: 14) {
            RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)
            RidiverseTextField(label: "Passwort", text: $password, isSecure: true)

            Button("Passwort vergessen?") {
                showForgotPassword = true
            }
            .font(.footnote)
            .foregroundColor(AppColor.accent)
            .frame(maxWidth: .infinity, alignment: .trailing)

            RidiversePrimaryButton(
                title: "Einloggen",
                isLoading: authViewModel.isLoading,
                isEnabled: acceptedTerms && !email.isEmpty && !password.isEmpty
            ) {
                Task { await authViewModel.login(email: email, password: password) }
            }
        }
        .padding(.horizontal, 24)
    }
}

private extension UIViewController {
    var topPresentedViewController: UIViewController {
        presentedViewController?.topPresentedViewController ?? self
    }
}
