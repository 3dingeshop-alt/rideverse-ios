import SwiftUI

struct GoogleProfileCompletionView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()
    @State private var selectedCategories: Set<VehicleCategory> = []

    private var birthDateEpochDay: Int64 {
        Int64(birthDate.timeIntervalSince1970 / 86400)
    }

    private var canSubmit: Bool {
        authViewModel.usernameAvailability == .available && !selectedCategories.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Profil fertigstellen")
                            .font(.title2.bold())
                            .foregroundColor(AppColor.textPrimary)
                        Text("Dein Google-Konto ist verbunden. Ergänze noch deine Angaben, damit wir dein Rideverse-Profil anlegen können.")
                            .font(.footnote)
                            .foregroundColor(AppColor.textSecondary)
                        if !authViewModel.googleProfileName.isEmpty && username.isEmpty {
                            Button("Google-Name übernehmen: \(authViewModel.googleProfileName)") {
                                username = authViewModel.googleProfileName
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(AppColor.accent)
                        }
                        RidiverseTextField(label: "Nutzername", text: $username)
                        UsernameAvailabilityHint(state: authViewModel.usernameAvailability)
                        Text("Deine Fahrzeuge")
                            .font(.headline)
                            .foregroundColor(AppColor.textPrimary)
                        VehicleCategoryMultiSelectRow(selected: $selectedCategories)
                        DatePicker(
                            "Geburtsdatum",
                            selection: $birthDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .foregroundColor(AppColor.textPrimary)
                        .tint(AppColor.accent)
                        if let error = authViewModel.errorMessage {
                            Text(error)
                                .font(.footnote)
                                .foregroundColor(AppColor.error)
                        }
                        RidiversePrimaryButton(
                            title: "Profil erstellen",
                            isLoading: authViewModel.isLoading,
                            isEnabled: canSubmit
                        ) {
                            Task {
                                await authViewModel.completeGoogleProfile(
                                    username: username,
                                    birthDateEpochDay: birthDateEpochDay,
                                    vehicleCategories: Array(selectedCategories)
                                )
                                if authViewModel.currentUser != nil { dismiss() }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Google-Anmeldung")
            .toolbarBackground(AppColor.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        authViewModel.cancelGoogleProfileCompletion()
                        dismiss()
                    }
                }
            }
        }
        .rideverseAppearance()
        .task(id: username) { await authViewModel.checkUsernameAvailability(username) }
    }
}
