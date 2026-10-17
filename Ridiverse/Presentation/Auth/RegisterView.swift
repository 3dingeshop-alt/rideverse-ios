import SwiftUI

struct RegisterView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()
    @State private var selectedCategories: Set<VehicleCategory> = []

    private var birthDateEpochDay: Int64 {
        Int64(birthDate.timeIntervalSince1970 / 86400)
    }

    private var canSubmit: Bool {
        !username.isEmpty && !email.isEmpty && password.count >= 6 && !selectedCategories.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Deine Fahrzeuge")
                            .font(.headline)
                            .foregroundColor(AppColor.onDark)
                        Text("Wähle mindestens eine Kategorie – damit personalisieren wir Feed, Garage, Shop und die Reparatur-Datenbank für dich.")
                            .font(.footnote)
                            .foregroundColor(AppColor.onDarkMuted)

                        VehicleCategoryMultiSelectRow(selected: $selectedCategories)

                        Divider().background(AppColor.onDarkMuted.opacity(0.3))

                        RidiverseTextField(label: "Nutzername", text: $username)
                        RidiverseTextField(label: "E-Mail", text: $email, keyboardType: .emailAddress)
                        RidiverseTextField(label: "Passwort (min. 6 Zeichen)", text: $password, isSecure: true)

                        DatePicker(
                            "Geburtsdatum",
                            selection: $birthDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .foregroundColor(AppColor.onDark)
                        .tint(AppColor.volt)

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
            .toolbarBackground(AppColor.backgroundDark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
