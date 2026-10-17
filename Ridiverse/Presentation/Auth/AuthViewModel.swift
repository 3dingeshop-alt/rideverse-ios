import Foundation
import FirebaseCore
import FirebaseFirestore

/// Hält den eingeloggten Nutzer app-weit (per EnvironmentObject) und die Login-/Registrierungs-Zustände.
@MainActor
final class AuthViewModel: ObservableObject {
    @Published var currentUser: User?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isCheckingSession = true
    @Published var isDeletingAccount = false
    /// Kurze Rückmeldung (z.B. Fehler beim Konto löschen), wird als Toast gezeigt.
    @Published var toastMessage: String?

    let repository = AuthRepository()
    private var userListener: ListenerRegistration?

    init() {
        guard FirebaseApp.app() != nil else {
            isCheckingSession = false
            return
        }
        Task { await bootstrap() }
    }

    private func bootstrap() async {
        currentUser = try? await repository.getCurrentUser()
        isCheckingSession = false
        attachListenerIfNeeded()
    }

    private func attachListenerIfNeeded() {
        guard repository.currentUserId != nil, userListener == nil else { return }
        userListener = repository.observeCurrentUser { [weak self] user in
            Task { @MainActor in
                if let user { self?.currentUser = user }
            }
        }
    }

    func login(email: String, password: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            currentUser = try await repository.login(email: email, password: password)
            attachListenerIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func register(
        email: String,
        password: String,
        username: String,
        birthDateEpochDay: Int64,
        vehicleCategories: [VehicleCategory]
    ) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            currentUser = try await repository.register(
                email: email,
                password: password,
                username: username,
                birthDateEpochDay: birthDateEpochDay,
                vehicleCategories: vehicleCategories
            )
            attachListenerIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func logout() {
        userListener?.remove()
        userListener = nil
        repository.logout()
        currentUser = nil
        errorMessage = nil
    }

    func updateVehicleCategories(_ categories: [VehicleCategory]) async {
        guard let uid = currentUser?.uid else { return }
        do {
            try await repository.updateVehicleCategories(uid: uid, categories: categories)
            currentUser?.vehicleCategories = categories
            toastMessage = "Gespeichert."
        } catch {
            toastMessage = "Speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func updateAvatar(jpegData: Data) async {
        guard let uid = currentUser?.uid else { return }
        do {
            let url = try await repository.updateAvatar(uid: uid, jpegData: jpegData)
            currentUser?.avatarUrl = url
        } catch {
            toastMessage = "Profilbild konnte nicht hochgeladen werden: \(error.localizedDescription)"
        }
    }

    /// Löscht das Konto. Bei nötiger frischer Anmeldung erscheint eine verständliche Meldung.
    func deleteAccount() async {
        guard let uid = currentUser?.uid, !isDeletingAccount else { return }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await repository.deleteAccount(uid: uid)
            userListener?.remove()
            userListener = nil
            currentUser = nil
        } catch {
            toastMessage = error.localizedDescription
        }
    }
}
