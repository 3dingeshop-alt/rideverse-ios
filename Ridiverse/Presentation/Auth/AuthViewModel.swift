import Foundation
import FirebaseCore
import FirebaseFirestore
import FirebaseMessaging
import FirebaseAuth
import GoogleSignIn
import UIKit

enum UsernameAvailability: Equatable {
    case idle, checking, available, taken, invalid, unavailable
}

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
    @Published var needsGoogleProfileCompletion = false
    @Published var googleProfileName = ""
    @Published private(set) var usernameAvailability: UsernameAvailability = .idle

    let repository = AuthRepository()
    private var userListener: ListenerRegistration?
    private var usernameCheckRequestID = UUID()

    func checkUsernameAvailability(_ value: String) async {
        let requestID = UUID()
        usernameCheckRequestID = requestID
        let clean = value.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            usernameAvailability = .idle
            return
        }
        guard clean.range(of: #"^[\p{L}\p{N}_.]{3,24}$"#, options: .regularExpression) != nil else {
            usernameAvailability = .invalid
            return
        }
        usernameAvailability = .checking
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
            let available = try await repository.checkUsernameAvailability(username: clean)
            guard usernameCheckRequestID == requestID else { return }
            usernameAvailability = available ? .available : .taken
        } catch is CancellationError {
            // A newer keystroke owns the next availability check.
        } catch {
            guard usernameCheckRequestID == requestID else { return }
            usernameAvailability = .unavailable
        }
    }

    init() {
        guard FirebaseApp.app() != nil else {
            isCheckingSession = false
            return
        }
        Task { await bootstrap() }
        observeFcmTokenRefresh()
    }

    private func bootstrap() async {
        currentUser = try? await repository.getCurrentUser()
        isCheckingSession = false
        attachListenerIfNeeded()
        await syncFcmTokenIfNeeded()
    }

    /// Wird einmalig beim Start registriert: AppDelegate meldet hierüber ein neues/aktualisiertes
    /// FCM-Token (z.B. nach Neuinstallation), siehe fcmTokenRefreshed in AppDelegate.swift.
    private func observeFcmTokenRefresh() {
        NotificationCenter.default.addObserver(forName: .fcmTokenRefreshed, object: nil, queue: .main) { [weak self] notification in
            guard let token = notification.userInfo?["token"] as? String else { return }
            Task { await self?.saveFcmToken(token) }
        }
    }

    /// Stellt sicher, dass das aktuelle FCM-Token am Nutzerdokument hinterlegt ist, sobald ein
    /// Nutzer angemeldet ist (z.B. direkt nach Login/Registrierung oder beim App-Start).
    private func syncFcmTokenIfNeeded() async {
        guard currentUser != nil else { return }
        if let token = try? await Messaging.messaging().token() {
            await saveFcmToken(token)
        }
    }

    private func saveFcmToken(_ token: String) async {
        guard let uid = currentUser?.uid else { return }
        try? await repository.updateFcmToken(uid: uid, token: token)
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
            await syncFcmTokenIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signInWithGoogle(presenting viewController: UIViewController) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil

        guard let clientID = FirebaseApp.app()?.options.clientID, !clientID.isEmpty else {
            isLoading = false
            errorMessage = "Google-Anmeldung ist noch nicht konfiguriert. Prüfe die iOS-OAuth-Daten in GoogleService-Info.plist."
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.signIn(withPresenting: viewController) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                defer { self.isLoading = false }
                if let error {
                    self.errorMessage = error.localizedDescription
                    return
                }
                guard let googleUser = result?.user,
                      let idToken = googleUser.idToken?.tokenString else {
                    self.errorMessage = "Google hat kein Anmeldetoken geliefert. Bitte versuche es erneut."
                    return
                }

                let credential = GoogleAuthProvider.credential(
                    withIDToken: idToken,
                    accessToken: googleUser.accessToken.tokenString
                )
                do {
                    if let user = try await self.repository.login(credential: credential) {
                        self.currentUser = user
                        self.attachListenerIfNeeded()
                        await self.syncFcmTokenIfNeeded()
                    } else {
                        self.googleProfileName = googleUser.profile?.name ?? ""
                        self.needsGoogleProfileCompletion = true
                    }
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func completeGoogleProfile(
        username: String,
        birthDateEpochDay: Int64,
        vehicleCategories: [VehicleCategory]
    ) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            currentUser = try await repository.completeGoogleRegistration(
                username: username,
                birthDateEpochDay: birthDateEpochDay,
                vehicleCategories: vehicleCategories
            )
            needsGoogleProfileCompletion = false
            attachListenerIfNeeded()
            await syncFcmTokenIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancelGoogleProfileCompletion() {
        repository.logout()
        GIDSignIn.sharedInstance.signOut()
        needsGoogleProfileCompletion = false
        googleProfileName = ""
        currentUser = nil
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
            await syncFcmTokenIfNeeded()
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

    func updateUsername(_ username: String) async {
        guard let uid = currentUser?.uid else { return }
        do {
            let result = try await repository.updateUsername(uid: uid, username: username)
            currentUser?.username = result.username
            currentUser?.usernameLower = result.username.lowercased()
            currentUser?.usernameChangedAtEpochMillis = result.changedAt
        } catch {
            toastMessage = error.localizedDescription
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
