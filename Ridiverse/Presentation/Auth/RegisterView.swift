import SwiftUI

struct RegisterView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()
    @State private var selectedCategories: Set<VehicleCategory> = []
    @State private var acceptedTerms = false

    private var birthDateEpochDay: Int64 {
        Int64(birthDate.timeIntervalSince1970 / 86400)
    }

    private var canSubmit: Bool {
        authViewModel.usernameAvailability == .available && !email.isEmpty && password.count >= 6 && !selectedCategories.isEmpty && acceptedTerms
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Deine Fahrzeuge")
                            .font(.headline)
                            .foregroundColor(AppColor.textPrimary)
                        Text("Wähle mindestens eine Kategorie – damit personalisieren wir Feed, Garage, Shop und die Reparatur-Datenbank für dich.")
                            .font(.footnote)
                            .foregroundColor(AppColor.textSecondary)

                        VehicleCategoryMultiSelectRow(selected: $selectedCategories)

                        Divider().background(AppColor.textSecondary.opacity(0.3))

                        RidiverseTextField(label: "Nutzername", text: $username)
                        UsernameAvailabilityHint(state: authViewModel.usernameAvailability)
                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)
                        RidiverseTextField(label: "Passwort (min. 6 Zeichen)", text: $password, isSecure: true)

                        DatePicker(
                            "Geburtsdatum",
                            selection: $birthDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .foregroundColor(AppColor.textPrimary)
                        .tint(AppColor.accent)

                        Divider().background(AppColor.textSecondary.opacity(0.3))
                        TermsAcceptanceRow(accepted: $acceptedTerms)

                        if let error = authViewModel.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundColor(AppColor.error)
                        }

                        RidiversePrimaryButton(
                            title: "Konto erstellen",
                            isLoading: authViewModel.isLoading,
                            isEnabled: canSubmit
                        ) {
                            Task {
                                await authViewModel.register(
                                    email: email,
                                    password: password,
                                    username: username,
                                    birthDateEpochDay: birthDateEpochDay,
                                    vehicleCategories: Array(selectedCategories)
                                )
                                if authViewModel.currentUser != nil {
                                    dismiss()
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Registrieren")
            .toolbarBackground(AppColor.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
        .rideverseAppearance()
        .task(id: username) { await authViewModel.checkUsernameAvailability(username) }
    }
}

struct UsernameAvailabilityHint: View {
    let state: UsernameAvailability

    var body: some View {
        Group {
            switch state {
            case .idle:
                EmptyView()
            case .checking:
                Text("Nutzername wird geprüft …").foregroundColor(AppColor.textSecondary)
            case .available:
                Text("Nutzername ist verfügbar.").foregroundColor(AppColor.accent)
            case .taken:
                Text("Dieser Nutzername ist bereits vergeben. Bitte wähle einen anderen.").foregroundColor(AppColor.error)
            case .invalid:
                Text("3–24 Zeichen: Buchstaben, Zahlen, Punkt oder Unterstrich.").foregroundColor(AppColor.error)
            case .unavailable:
                Text("Nutzername konnte nicht geprüft werden. Bitte versuche es erneut.").foregroundColor(AppColor.error)
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
