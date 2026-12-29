import Foundation
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import FirebaseMessaging
import FirebaseAuth
import GoogleSignIn
import AuthenticationServices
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
    @Published var needsProfileCompletion = false
    @Published var profileName = ""
    @Published var profileCompletionProvider = "Google"
    @Published private(set) var usernameAvailability: UsernameAvailability = .idle
    /// Passwort-Konto ist angemeldet, aber die E-Mail-Adresse ist noch nicht bestätigt (Google-
    /// Konten sind immer schon verifiziert und setzen das nie).
    @Published var needsEmailVerification = false
    /// Transiente Hinweise für den "E-Mail bestätigen"-Screen (erneut gesendet / noch ausstehend).
    @Published var verificationMessage: String?
    /// Bestätigungstext für den "Passwort vergessen"-Screen.
    @Published var passwordResetMessage: String?
    @Published private(set) var passwordResetFailed = false
    @Published private(set) var isSendingPasswordReset = false
    private static let passwordResetKey = "rideverse.passwordReset.sentAt"
    /// Sekunden, bis die nächste E-Mail angefordert werden kann (0 = sofort). Übersteht das Schließen der Seite.
    static func passwordResetWait(at now: Date) -> Int {
        let passed = now.timeIntervalSince1970 - UserDefaults.standard.double(forKey: passwordResetKey)
        return passed >= 0 && passed < 60 ? Int((60 - passed).rounded(.up)) : 0
    }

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
                self?.currentUser = user
                if user == nil {self?.userListener?.remove();self?.userListener=nil}
            }
        }
    }

    func login(email: String, password: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let user = try await repository.login(email: email, password: password)
            if await repository.needsEmailVerification() {
                needsEmailVerification = true
            } else {
                currentUser = user
                attachListenerIfNeeded()
                await syncFcmTokenIfNeeded()
            }
        } catch AuthRepositoryError.profileNotFound {
            // Konto ohne Profil (abgebrochene Registrierung): Profil jetzt fertigstellen.
            profileName = ""
            profileCompletionProvider = "E-Mail"
            needsProfileCompletion = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// „Konto existiert schon“ (andere Anmeldeart) auf Deutsch statt der englischen Firebase-Meldung.
    private func signInMessage(_ error: Error) -> String {
        if (error as NSError).code == AuthErrorCode.accountExistsWithDifferentCredential.rawValue {
            return featureText("Zu dieser E-Mail gibt es schon ein Konto mit einer anderen Anmeldeart. Melde dich so an wie beim ersten Mal (Google oder E-Mail und Passwort).",
                               "There is already an account for this email with another sign-in method. Sign in the way you did first (Google or email and password).")
        }
        return error.localizedDescription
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
                    self.errorMessage = featureText("Google hat kein Anmeldetoken geliefert. Bitte versuche es erneut.", "Google did not return a sign-in token. Please try again.")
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
                        self.profileName = googleUser.profile?.name ?? ""
                        self.profileCompletionProvider = "Google"
                        self.needsProfileCompletion = true
                    }
                } catch {
                    self.errorMessage = self.signInMessage(error)
                }
            }
        }
    }

    // MARK: - Mit Apple fortfahren

    // The Apple sheet can call the request closure more than once (for example after
    // a presentation retry). Reusing the nonce while that flow is open is important:
    // Firebase compares the raw nonce with the hash Apple put into the ID token.
    private var appleRawNonce: String?

    /// Vom Apple-Knopf aufgerufen, bevor das Anmeldefenster erscheint: Einmalwert erzeugen, nur dessen SHA-256 geht an Apple.
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        if appleRawNonce == nil { appleRawNonce = AppleSignInNonce.random() }
        request.requestedScopes = [.fullName, .email]
        request.nonce = AppleSignInNonce.sha256(appleRawNonce ?? "")
        errorMessage = nil
    }

    /// Vom Apple-Knopf nach dem Anmeldefenster aufgerufen. Bestehendes Konto → angemeldet; neues Konto → Profil vervollständigen
    /// (derselbe Ablauf wie bei Google: Nutzername, Fahrzeuge).
    func handleAppleCompletion(_ result: Result<ASAuthorization, Error>) {
        guard !isLoading else { return }
        switch result {
        case .failure(let error):
            appleRawNonce = nil
            if (error as? ASAuthorizationError)?.code != .canceled { errorMessage = error.localizedDescription }
        case .success(let authorization):
            guard let rawNonce = appleRawNonce, !rawNonce.isEmpty else {
                errorMessage = featureText("Apple-Anmeldung konnte nicht vorbereitet werden. Bitte versuche es erneut.", "Apple sign-in could not be prepared. Please try again.")
                return
            }
            // Consume it before any async work can trigger another Apple request.
            appleRawNonce = nil
            isLoading = true
            Task { @MainActor in
                defer { isLoading = false }
                do {
                    let apple = try AppleSignInResult.make(from: authorization, rawNonce: rawNonce)
                    if let user = try await repository.login(credential: apple.credential) {
                        currentUser = user
                        attachListenerIfNeeded()
                        await syncFcmTokenIfNeeded()
                    } else {
                        profileName = apple.fullName
                        profileCompletionProvider = "Apple"
                        needsProfileCompletion = true
                    }
                } catch {
                    errorMessage = signInMessage(error)
                }
            }
        }
    }

    func completeProfile(
        username: String,
        vehicleCategories: [VehicleCategory]
    ) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let user = try await repository.completeGoogleRegistration(
                username: username,
                vehicleCategories: vehicleCategories
            )
            await acceptCurrentLegalTerms()
            needsProfileCompletion = false
            if await repository.needsEmailVerification() {
                needsEmailVerification = true
            } else {
                currentUser = user
                attachListenerIfNeeded()
                await syncFcmTokenIfNeeded()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Bestätigt serverseitig die schon auf dem Registrierungs-/Profil-Screen angehakte Zustimmung, damit das
    /// `LegalConsentView`-Gate nach dem Login nicht nochmal fragt. Schlägt der Aufruf fehl (kein Netz o. ä.),
    /// fängt dieses Gate es ohnehin ab – deshalb hier bewusst stumm (`try?`).
    private func acceptCurrentLegalTerms() async {
        let repo = LegalConsentRepository()
        guard let state = try? await repo.load() else { return }
        _ = try? await repo.accept(version: state.currentVersion, emailUpdates: false)
    }

    func cancelGoogleProfileCompletion() {
        Task {
        await repository.logout()
        GIDSignIn.sharedInstance.signOut()
        needsProfileCompletion = false
        profileName = ""
        profileCompletionProvider = "Google"
        currentUser = nil
        }
    }

    func register(
        email: String,
        password: String,
        username: String,
        vehicleCategories: [VehicleCategory]
    ) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let user = try await repository.register(
                email: email,
                password: password,
                username: username,
                vehicleCategories: vehicleCategories
            )
            await acceptCurrentLegalTerms()
            if await repository.needsEmailVerification() {
                needsEmailVerification = true
            } else {
                currentUser = user
                attachListenerIfNeeded()
                await syncFcmTokenIfNeeded()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Erneut anfordern, solange der "E-Mail bestätigen"-Screen angezeigt wird.
    func resendVerificationEmail() async {
        do {
            try await repository.resendVerificationEmail()
            verificationMessage = featureText("E-Mail wurde erneut gesendet.", "The email was sent again.")
        } catch {
            verificationMessage = error.localizedDescription
        }
    }

    /// Prüft erneut, ob die E-Mail inzwischen bestätigt wurde, und schaltet die App dann frei.
    func checkEmailVerifiedAndContinue() async {
        if await repository.needsEmailVerification() {
            verificationMessage = featureText("Noch nicht bestätigt. Bitte öffne den Link in der E-Mail und versuche es dann erneut.", "Not confirmed yet. Please open the link in the email and try again.")
            return
        }
        needsEmailVerification = false
        verificationMessage = nil
        currentUser = try? await repository.getCurrentUser()
        attachListenerIfNeeded()
        await syncFcmTokenIfNeeded()
    }

    /// Abmelden vom "E-Mail bestätigen"-Screen, z.B. um sich mit einem anderen Konto anzumelden.
    func logoutFromVerificationGate() {
        Task {
        await repository.logout()
        needsEmailVerification = false
        verificationMessage = nil
        currentUser = nil
        }
    }

    func sendPasswordReset(email: String) async {
        guard !isSendingPasswordReset else { return }
        isSendingPasswordReset = true
        passwordResetMessage = nil
        defer { isSendingPasswordReset = false }
        do { try await repository.sendPasswordResetEmail(email: email) } catch {
            // Der Server antwortet für bekannte, unbekannte und gerade gesperrte Adressen gleich. Ein Fehler hier ist also immer
            // eine echte Störung und verrät nichts über ein Konto.
            let failure = error as NSError
            let offline = failure.domain == NSURLErrorDomain || failure.code == FunctionsErrorCode.deadlineExceeded.rawValue
            passwordResetFailed = true
            passwordResetMessage = offline
                ? featureText("Keine Verbindung. Es wurde keine E-Mail verschickt, bitte versuche es erneut.", "No connection. No email was sent, please try again.")
                : featureText("Unser Server nimmt gerade keine Anfragen an. Es wurde keine E-Mail verschickt. Bitte versuche es später noch einmal.", "Our server is not accepting requests right now. No email was sent. Please try again later.")
            return
        }
        passwordResetFailed = false
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.passwordResetKey)
        passwordResetMessage = featureText("Falls für diese Adresse ein Konto existiert, haben wir dir einen Link zum Zurücksetzen geschickt.", "If an account exists for this address, we have sent you a reset link.")
    }

    func logout() {
        Task {
        userListener?.remove()
        userListener = nil
        await repository.logout()
        currentUser = nil
        errorMessage = nil
        }
    }

    // Profiländerungen gelten sofort in der Oberfläche; scheitert das Speichern, kommt der alte Stand zurück.

    func updateVehicleCategories(_ categories: [VehicleCategory]) async {
        guard let uid = currentUser?.uid else { return }
        let before = currentUser?.vehicleCategories ?? []
        currentUser?.vehicleCategories = categories
        do {
            try await repository.updateVehicleCategories(uid: uid, categories: categories)
        } catch {
            currentUser?.vehicleCategories = before
            toastMessage = featureText("Speichern fehlgeschlagen: ", "Could not save: ") + error.localizedDescription
        }
    }

    func updateUsername(_ username: String) async {
        guard let uid = currentUser?.uid else { return }
        let before = currentUser
        let wanted = username.trimmingCharacters(in: .whitespacesAndNewlines)
        currentUser?.username = wanted
        do {
            let result = try await repository.updateUsername(uid: uid, username: username)
            currentUser?.username = result.username
            currentUser?.usernameLower = result.username.lowercased()
            currentUser?.usernameChangedAtEpochMillis = result.changedAt
        } catch {
            if let before {
                currentUser?.username = before.username
                currentUser?.usernameLower = before.usernameLower
            }
            toastMessage = error.localizedDescription
        }
    }

    func markAdventIntroSeen() async {
        guard let uid = currentUser?.uid else { return }
        currentUser?.adventIntroV2SeenAt = Date().timeIntervalSince1970 * 1000
        try? await repository.markAdventIntroSeen(uid: uid)
    }

    func updateBio(_ bio: String) async {
        guard let uid = currentUser?.uid else { return }
        let before = currentUser?.bio ?? ""
        currentUser?.bio = bio
        do { currentUser?.bio = try await repository.updateBio(uid: uid, bio: bio) }
        catch {
            currentUser?.bio = before
            toastMessage = error.localizedDescription
        }
    }

    @discardableResult
    func updateAvatar(jpegData: Data) async -> Bool {
        guard let uid = currentUser?.uid else { return false }
        do {
            let url = try await repository.updateAvatar(uid: uid, jpegData: jpegData)
            currentUser?.avatarUrl = url
            return true
        } catch {
            toastMessage = featureText("Profilbild konnte nicht hochgeladen werden: ", "Could not upload profile picture: ") + error.localizedDescription
            return false
        }
    }

    @discardableResult
    func updateBanner(jpegData: Data) async -> Bool {
        guard let uid = currentUser?.uid else { return false }
        do {
            let url = try await repository.updateBanner(uid: uid, jpegData: jpegData)
            currentUser?.bannerUrl = url
            return true
        } catch {
            toastMessage = featureText("Banner konnte nicht hochgeladen werden: ", "Could not upload banner: ") + error.localizedDescription
            return false
        }
    }

    func removeBanner() async {
        guard let uid = currentUser?.uid else { return }
        let before = currentUser?.bannerUrl
        currentUser?.bannerUrl = nil
        do {
            try await repository.removeBanner(uid: uid)
        } catch {
            currentUser?.bannerUrl = before
            toastMessage = error.localizedDescription
        }
    }

    func removeAvatar() async {
        guard let uid = currentUser?.uid else { return }
        let before = currentUser?.avatarUrl
        currentUser?.avatarUrl = nil
        do {
            try await repository.removeAvatar(uid: uid)
        } catch {
            currentUser?.avatarUrl = before
            toastMessage = error.localizedDescription
        }
    }

    /// Falls ein Passwort-Konto erneut bestätigen muss: zeigt den Passwort-Dialog und wartet auf die Eingabe.
    @Published var showPasswordReauthPrompt = false
    private var pendingPasswordReauth: CheckedContinuation<String, Error>?

    /// Löscht das Konto. Braucht Firebase dafür eine frische Anmeldung, wird sie automatisch mit demselben
    /// Anbieter angefordert, mit dem das Konto tatsächlich angemeldet ist (Apple/Google/Passwort) – kein
    /// Zurück zum normalen Anmeldebildschirm mehr, wo eine falsche Auswahl (z. B. Apple statt Google) in
    /// einem ganz anderen Konto landen konnte (Rückmeldung 09.12.).
    func deleteAccount() async {
        guard let uid = currentUser?.uid, !isDeletingAccount else { return }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            // Apple verlangt beim Löschen eines mit Apple angelegten Kontos das Widerrufen des Tokens (Richtlinie 5.1.1(v)).
            // Dafür wird eine frische Apple-Anmeldung gebraucht; sie ersetzt zugleich die „frische Anmeldung“ für das Löschen.
            if Auth.auth().currentUser?.providerData.contains(where: { $0.providerID == "apple.com" }) == true {
                let reauth = AppleReauthenticator()
                let apple = try await reauth.authenticate()
                try await Auth.auth().currentUser?.reauthenticate(with: apple.credential)
                if let code = apple.authorizationCode {
                    // Firebase kann den Apple-Code-Flow im Projekt deaktiviert haben.
                    // Das darf die eigentliche Kontolöschung nicht blockieren: Die
                    // Apple-Neuanmeldung ist bereits frisch erfolgt und der Firebase-
                    // Benutzer wird unmittelbar danach serverseitig entfernt.
                    try? await Auth.auth().revokeToken(withAuthorizationCode: code)
                }
            }
            do {
                try await repository.deleteAccount(uid: uid)
            } catch AuthRepositoryError.reauthenticationRequired {
                try await reauthenticateWithOwnProvider()
                try await repository.deleteAccount(uid: uid)
            }
            ComposerDraft.clear(uid)
            PrivatePostStore.deleteAll(uid: uid)
            ChatOutboxStore.clear()
            CountdownAudio.shared.stopAll()
            userListener?.remove()
            userListener = nil
            currentUser = nil
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    /// Holt bei Bedarf eine frische Anmeldung – mit genau dem Anbieter des aktuellen Kontos, nie mit einer
    /// freien Auswahl. Apple wurde oben bereits unbedingt erneuert.
    private func reauthenticateWithOwnProvider() async throws {
        guard let user = Auth.auth().currentUser else { throw AuthRepositoryError.notSignedIn }
        let providers = Set(user.providerData.map(\.providerID))
        if providers.contains("google.com") {
            guard let viewController = AdService.topViewController() else { throw AuthRepositoryError.reauthenticationRequired }
            let credential = try await googleCredential(presenting: viewController)
            try await user.reauthenticate(with: credential)
        } else if providers.contains("password"), let email = user.email {
            let password = try await requestPassword()
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: password))
        }
    }

    private func googleCredential(presenting viewController: UIViewController) async throws -> AuthCredential {
        guard let clientID = FirebaseApp.app()?.options.clientID, !clientID.isEmpty else { throw AuthRepositoryError.reauthenticationRequired }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        return try await withCheckedThrowingContinuation { continuation in
            GIDSignIn.sharedInstance.signIn(withPresenting: viewController) { result, error in
                if let error { continuation.resume(throwing: error); return }
                guard let googleUser = result?.user, let idToken = googleUser.idToken?.tokenString else {
                    continuation.resume(throwing: AuthRepositoryError.reauthenticationRequired); return
                }
                continuation.resume(returning: GoogleAuthProvider.credential(withIDToken: idToken, accessToken: googleUser.accessToken.tokenString))
            }
        }
    }

    private func requestPassword() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            pendingPasswordReauth = continuation
            showPasswordReauthPrompt = true
        }
    }

    func submitPasswordReauth(_ password: String) {
        showPasswordReauthPrompt = false
        pendingPasswordReauth?.resume(returning: password)
        pendingPasswordReauth = nil
    }

    func cancelPasswordReauth() {
        showPasswordReauthPrompt = false
        pendingPasswordReauth?.resume(throwing: AuthRepositoryError.reauthenticationRequired)
        pendingPasswordReauth = nil
    }
}
