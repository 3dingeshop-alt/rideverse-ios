import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
import FirebaseFunctions

enum AuthRepositoryError: LocalizedError {
    case profileNotFound
    case emailTaken
    case invalidServerResponse
    case accountBanned
    case tooYoung(minAge: Int)
    case usernameTaken
    case notSignedIn
    case reauthenticationRequired

    var errorDescription: String? {
        switch self {
        case .profileNotFound: return featureText("Nutzerprofil nicht gefunden.", "User profile not found.")
        case .emailTaken: return featureText("Zu dieser E-Mail gibt es schon ein Konto. Melde dich an (auch mit Google oder Apple möglich) oder setze das Passwort zurück.", "There is already an account for this email. Sign in (Google or Apple work too) or reset the password.")
        case .invalidServerResponse: return featureText("Ungültige Serverantwort. Bitte versuche es erneut.", "Invalid server response. Please try again.")
        case .accountBanned: return featureText("Dieses Konto wurde gesperrt.", "This account has been suspended.")
        case .tooYoung(let minAge): return featureText("Registrierung erst ab \(minAge) Jahren möglich.", "You must be at least \(minAge) years old to sign up.")
        case .usernameTaken: return featureText("Dieser Nutzername ist bereits vergeben. Bitte wähle einen anderen.", "This username is already taken. Please choose another.")
        case .notSignedIn: return featureText("Nicht angemeldet.", "Not signed in.")
        case .reauthenticationRequired:
            return featureText("Aus Sicherheitsgründen musst du dich zum Löschen kurz neu anmelden. Bitte melde dich ab, logge dich wieder ein und lösche das Konto dann direkt erneut.", "For security you need to sign in again before deleting. Please sign out, sign back in and then delete the account right away.")
        }
    }
}

/// Firebase Auth + das zugehörige users/{uid}-Dokument (Pendant zu AuthRepositoryImpl.kt).
final class AuthRepository {
    /// Muss mit AdminConfig.kt und den Firestore-Regeln übereinstimmen.
    private let adminEmails: Set<String> = ["s60560925@gmail.com"]

    private var auth: Auth { Auth.auth() }
    private var db: Firestore { Firestore.firestore() }
    private var storage: Storage { Storage.storage() }
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    var currentUserId: String? { auth.currentUser?.uid }

    /// E-Mail-Adresse der laufenden Sitzung, für den "E-Mail bestätigen"-Screen.
    var currentUserEmail: String? { auth.currentUser?.email }

    private func isAdminEmail(_ email: String) -> Bool {
        adminEmails.contains(email.lowercased())
    }

    // MARK: - Registrierung / Login

    func register(
        email: String,
        password: String,
        username: String,
        birthDateEpochDay: Int64,
        vehicleCategories: [VehicleCategory]
    ) async throws -> User {
        let birthDate = Date(timeIntervalSince1970: TimeInterval(birthDateEpochDay) * 86400)
        let age = Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
        guard let ageMode = AgeMode.fromAge(age) else {
            throw AuthRepositoryError.tooYoung(minAge: AgeMode.minRegistrationAge)
        }

        let cleanUsername = normalizedUsername(username)
        guard try await checkUsernameAvailability(username: cleanUsername) else {
            throw AuthRepositoryError.usernameTaken
        }

        let result: AuthDataResult
        do {
            result = try await auth.createUser(withEmail: email, password: password)
        } catch let error as NSError where error.code == AuthErrorCode.emailAlreadyInUse.rawValue {
            // Frueherer Versuch brach nach der Kontoanlage ab: mit demselben Passwort hier weitermachen.
            guard let existing = try? await auth.signIn(withEmail: email, password: password) else { throw AuthRepositoryError.emailTaken }
            if try await fetchUser(uid: existing.user.uid, healAdminRole: false) != nil {
                try? auth.signOut()
                throw AuthRepositoryError.emailTaken
            }
            result = existing
        }
        let uid = result.user.uid

        let user = User(
            uid: uid,
            username: cleanUsername,
            usernameLower: usernameKey(cleanUsername),
            email: email,
            birthDateEpochDay: birthDateEpochDay,
            ageMode: ageMode,
            vehicleCategories: vehicleCategories,
            isPlus: false,
            role: isAdminEmail(email) ? .admin : .member,
            createdAtEpochMillis: .nowMillis
        )
        do {
            try await createUserProfile(username: cleanUsername, birthDateEpochDay: birthDateEpochDay, vehicleCategories: vehicleCategories)
        } catch {
            // Gerätesperre (code 8) oder vergebener Name: kein leeres Konto zurücklassen.
            if isUsernameTaken(error) || (error as NSError).code == FunctionsErrorCode.resourceExhausted.rawValue { try? await result.user.delete() }
            throw error
        }
        return user
    }

    func login(email: String, password: String) async throws -> User {
        let result = try await auth.signIn(withEmail: email, password: password)
        guard let user = try await fetchUser(uid: result.user.uid, healAdminRole: true) else {
            throw AuthRepositoryError.profileNotFound
        }
        if user.isBanned {
            await SuspensionNotice.shared.show(user)
            await IOSOnlinePresence.shared.stopForSignOut()
            throw AuthRepositoryError.accountBanned
        }
        return user
    }

    func login(credential: AuthCredential) async throws -> User? {
        let result = try await auth.signIn(with: credential)
        guard let user = try await fetchUser(uid: result.user.uid, healAdminRole: true) else {
            return nil
        }
        if user.isBanned {
            await SuspensionNotice.shared.show(user)
            await IOSOnlinePresence.shared.stopForSignOut()
            throw AuthRepositoryError.accountBanned
        }
        return user
    }

    func completeGoogleRegistration(
        username: String,
        birthDateEpochDay: Int64,
        vehicleCategories: [VehicleCategory]
    ) async throws -> User {
        guard let firebaseUser = auth.currentUser else {
            throw AuthRepositoryError.notSignedIn
        }
        let birthDate = Date(timeIntervalSince1970: TimeInterval(birthDateEpochDay) * 86400)
        let age = Calendar.current.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
        guard let ageMode = AgeMode.fromAge(age) else {
            throw AuthRepositoryError.tooYoung(minAge: AgeMode.minRegistrationAge)
        }
        let email = firebaseUser.email ?? ""
        let cleanUsername = normalizedUsername(username)
        guard try await checkUsernameAvailability(username: cleanUsername) else {
            throw AuthRepositoryError.usernameTaken
        }
        let user = User(
            uid: firebaseUser.uid,
            username: cleanUsername,
            usernameLower: usernameKey(cleanUsername),
            email: email,
            birthDateEpochDay: birthDateEpochDay,
            ageMode: ageMode,
            vehicleCategories: vehicleCategories,
            isPlus: false,
            role: isAdminEmail(email) ? .admin : .member,
            avatarUrl: firebaseUser.photoURL?.absoluteString,
            createdAtEpochMillis: .nowMillis
        )
        try await createUserProfile(username: cleanUsername, birthDateEpochDay: birthDateEpochDay, vehicleCategories: vehicleCategories)
        return user
    }

    @MainActor func logout() async {
        await IOSOnlinePresence.shared.stopForSignOut()
        await PushDeviceRegistration.shared.unregister()
        try? auth.signOut()
    }

    /// Prüft nach einem frischen Reload, ob die aktuelle Sitzung noch die E-Mail-Bestätigung
    /// braucht (nur Passwort-Konten; Google-Anmeldungen sind immer schon verifiziert).
    func needsEmailVerification() async -> Bool {
        guard let user = auth.currentUser else { return false }
        try? await user.reload()
        guard let refreshed = auth.currentUser else { return false }
        let isPasswordProvider = refreshed.providerData.contains { $0.providerID == "password" }
        return isPasswordProvider && !refreshed.isEmailVerified
    }

    /// Fordert erneut eine Bestätigungs-E-Mail für die aktuelle Sitzung an (serverseitig
    /// rate-limited gegen Spam).
    func resendVerificationEmail() async throws {
        _ = try await functions.httpsCallable("resendVerificationEmail").call([:])
    }

    /// Löst den "Passwort vergessen"-Versand aus. Verrät nicht, ob die Adresse registriert ist –
    /// der Server antwortet in jedem Fall gleich.
    func sendPasswordResetEmail(email: String) async throws {
        _ = try await functions.httpsCallable("sendPasswordResetEmail").call(["email": email])
    }

    func getCurrentUser() async throws -> User? {
        guard let uid = currentUserId else { return nil }
        let user = try await fetchUser(uid: uid, healAdminRole: true)
        if user?.isBanned == true {
            if let user { await SuspensionNotice.shared.show(user) }
            await IOSOnlinePresence.shared.stopForSignOut()
            return nil
        }
        return user
    }

    /// Live-Beobachtung des eigenen Profils (Snapshot-Listener).
    func observeCurrentUser(onChange: @escaping (User?) -> Void) -> ListenerRegistration? {
        guard let uid = currentUserId else {
            onChange(nil)
            return nil
        }
        let document = db.collection("users").document(uid)
        var profile: [String: Any]?
        var privateData: [String: Any]?
        var profileFromCache = true
        // Firestore ruft beide Beobachter nacheinander auf dem Hauptthread auf.
        let publish = { [weak self] in
            guard let data = profile else { return }
            let user = User(uid: uid, data: data.merging(privateData ?? [:]) { _, own in own })
            let cached = profileFromCache
            Task { @MainActor in
                guard let self, self.currentUserId == uid else { return }
                if user.isBanned && cached { return }
                if user.isBanned {
                    SuspensionNotice.shared.show(user)
                    await IOSOnlinePresence.shared.stopForSignOut()
                    onChange(nil)
                } else { onChange(user) }
            }
        }
        // includeMetadataChanges: sonst kommt bei unveränderten Daten keine Bestätigung vom Server nach dem Zwischenspeicher.
        let main = document.addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
            guard error == nil, let data = snapshot?.data() else { return }
            profileFromCache = snapshot?.metadata.isFromCache ?? true
            profile = data
            publish()
        }
        let own = document.collection("private").document("account").addSnapshotListener { snapshot, error in
            guard error == nil else { return }
            privateData = snapshot?.data()
            publish()
        }
        return CombinedListener([main, own])
    }

    func getUserById(uid: String) async throws -> User? {
        let snapshot = try await db.collection("users").document(uid).getDocument()
        guard let data = snapshot.data() else { return nil }
        return User(uid: uid, data: data)
    }

    // MARK: - Profil

    func updateVehicleCategories(uid: String, categories: [VehicleCategory]) async throws {
        try await db.collection("users").document(uid)
            .updateData(["vehicleCategories": Array(Set(categories.map { $0.wireValue })), "vehicleCategoryDetails": categories.map { $0.rawValue }])
    }

    func updatePrivacySettings(uid: String, followListVisibility: String, chatRequestsPrivacy: String) async throws {
        guard uid == currentUserId else { throw AuthRepositoryError.notSignedIn }
        try await db.collection("users").document(uid).updateData([
            "followListVisibility": followListVisibility,
            "chatRequestsPrivacy": chatRequestsPrivacy,
        ])
    }

    /// Ändert den öffentlichen Nutzernamen über die serverseitige 14-Tage-Sperre.
    func updateUsername(uid: String, username: String) async throws -> (username: String, changedAt: Int64) {
        guard uid == currentUserId else { throw AuthRepositoryError.notSignedIn }
        let responseData: Any
        do {
            responseData = try await functions.httpsCallable("updateUsername")
                .call(["username": normalizedUsername(username)])
                .data
        } catch {
            if isUsernameTaken(error) { throw AuthRepositoryError.usernameTaken }
            throw error
        }
        guard let data = responseData as? [String: Any],
              let updatedName = data["username"] as? String else {
            throw AuthRepositoryError.invalidServerResponse
        }
        let changedAt = (data["usernameChangedAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        return (updatedName, changedAt)
    }

    private func createUserProfile(username: String, birthDateEpochDay: Int64, vehicleCategories: [VehicleCategory]) async throws {
        do {
            _ = try await functions.httpsCallable("createUserProfile").call([
                "deviceKey": DeviceIdentity.key,
                "username": username,
                "birthDateEpochDay": birthDateEpochDay,
                // Grundkategorien für den bisherigen Server, die genauen Arten zusätzlich (neuer Server).
                "vehicleCategories": Array(Set(vehicleCategories.map(\.serverValue))),
                "vehicleCategoryDetails": vehicleCategories.map(\.rawValue),
                "language": Locale.preferredLanguages.first ?? "en",
            ])
        } catch {
            if isUsernameTaken(error) { throw AuthRepositoryError.usernameTaken }
            throw error
        }
    }

    func checkUsernameAvailability(username: String) async throws -> Bool {
        let response = try await functions.httpsCallable("checkUsernameAvailability")
            .call(["username": normalizedUsername(username)])
        guard let data = response.data as? [String: Any],
              let available = data["available"] as? Bool else {
            throw AuthRepositoryError.invalidServerResponse
        }
        return available
    }

    private func normalizedUsername(_ username: String) -> String {
        username.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func usernameKey(_ username: String) -> String {
        username.lowercased(with: Locale(identifier: "en_US_POSIX"))
    }

    private func isUsernameTaken(_ error: Error) -> Bool {
        if let repositoryError = error as? AuthRepositoryError, case .usernameTaken = repositoryError {
            return true
        }
        let nsError = error as NSError
        return nsError.domain.localizedCaseInsensitiveContains("functions") && nsError.code == 6
    }

    /// Hinterlegt das aktuelle FCM-Push-Token dieses Geräts am Nutzerdokument (Pendant zu
    /// AuthRepositoryImpl.updateFcmToken auf Android), damit Cloud Functions Push-Benachrichtigungen
    /// zustellen können (Kommentare, Likes, Verified-Badge usw.).
    func updateFcmToken(uid: String, token: String) async throws {
        guard auth.currentUser?.uid == uid else { return }
        try await PushDeviceRegistration.shared.register(token:token)
    }

    /// Speichert die Bio (höchstens 150 Zeichen) im eigenen users/{uid}-Dokument.
    func updateBio(uid: String, bio: String) async throws -> String {
        let filtered = String(String.UnicodeScalarView(bio.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" }))
        let clean = String(filtered.trimmingCharacters(in: .whitespacesAndNewlines).prefix(150))
        try await db.collection("users").document(uid).updateData(["bio": clean])
        return clean
    }

    /// Merkt im Konto, dass das Einführungsfenster zum Adventskalender bestätigt wurde.
    func markAdventIntroSeen(uid: String) async throws {
        try await db.collection("users").document(uid).updateData(["adventIntroV2SeenAt": Date().timeIntervalSince1970 * 1000])
    }

    func updateAvatar(uid: String, jpegData: Data) async throws -> String {
        let ref = storage.reference().child("users/\(uid)/avatar.jpg")
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(jpegData, metadata: metadata)
        let url = try await ref.downloadURL().absoluteString
        try await db.collection("users").document(uid).updateData(["avatarUrl": url])
        // Bereits veröffentlichte Videos/Posts zeigen sonst weiterhin das alte Profilbild
        // (authorAvatarUrl ist denormalisiert) – best-effort nachziehen.
        await fanOut(uid: uid, collection: "shorts", field: "authorAvatarUrl", value: url)
        await fanOut(uid: uid, collection: "posts", field: "authorAvatarUrl", value: url)
        return url
    }

    func updateBanner(uid: String, jpegData: Data) async throws -> String {
        let ref = storage.reference().child("users/\(uid)/banner.jpg")
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(jpegData, metadata: metadata)
        let url = try await ref.downloadURL().absoluteString
        try await db.collection("users").document(uid).updateData(["bannerUrl": url])
        return url
    }

    func removeBanner(uid: String) async throws {
        try await db.collection("users").document(uid).updateData(["bannerUrl": NSNull()])
    }

    func removeAvatar(uid: String) async throws {
        try await db.collection("users").document(uid).updateData(["avatarUrl": NSNull()])
        await fanOut(uid: uid, collection: "shorts", field: "authorAvatarUrl", value: NSNull())
        await fanOut(uid: uid, collection: "posts", field: "authorAvatarUrl", value: NSNull())
    }

    private func fanOut(uid: String, collection: String, field: String, value: Any) async {
        guard let docs = try? await db.collection(collection).whereField("authorUid", isEqualTo: uid).getDocuments().documents else { return }
        var index = 0
        while index < docs.count {
            let chunk = docs[index..<min(index + 400, docs.count)]
            let batch = db.batch()
            for doc in chunk { batch.updateData([field: value], forDocument: doc.reference) }
            try? await batch.commit()
            index += 400
        }
    }

    // MARK: - Konto löschen

    /// (1) Eigene Inhalte aufräumen (best-effort), (2) users/{uid} löschen, (3) Auth-Konto löschen.
    /// Braucht Firebase eine frische Anmeldung, wird VOR jeder Löschung
    /// `reauthenticationRequired` geworfen – so entsteht kein halb gelöschter Zustand.
    func deleteAccount(uid: String) async throws {
        guard let firebaseUser = auth.currentUser, firebaseUser.uid == uid else {
            throw AuthRepositoryError.notSignedIn
        }

        if let tokenResult = try? await firebaseUser.getIDTokenResult(),
           Date().timeIntervalSince(tokenResult.authDate) > 270 {
            throw AuthRepositoryError.reauthenticationRequired
        }

        do {
            _ = try await functions.httpsCallable("deleteAccount").call([:])
            UserDefaults.standard.removeObject(forKey:"repair-history-"+uid)
            UserDefaults.standard.dictionaryRepresentation().keys.filter {$0.hasPrefix("interest_\(uid)_")}.forEach {UserDefaults.standard.removeObject(forKey:$0)}
            await IOSOnlinePresence.shared.stopForSignOut()
            try auth.signOut()
        } catch let error as NSError {
            if error.domain == FunctionsErrorDomain && error.code == FunctionsErrorCode.failedPrecondition.rawValue {
                throw AuthRepositoryError.reauthenticationRequired
            }
            throw error
        }
    }

    private func cleanUpOwnContent(uid: String) async {
        for collection in ["shorts", "posts"] {
            if let docs = try? await db.collection(collection).whereField("authorUid", isEqualTo: uid).getDocuments().documents {
                for doc in docs {
                    if collection == "shorts" {
                        try? await storage.reference().child("shorts/\(doc.documentID)/video.mp4").delete()
                    } else {
                        try? await storage.reference().child("posts/\(doc.documentID)/image.jpg").delete()
                    }
                    try? await doc.reference.delete()
                }
            }
        }
        if let comments = try? await db.collectionGroup("comments").whereField("authorUid", isEqualTo: uid).getDocuments().documents {
            for doc in comments {
                let parent = doc.reference.parent.parent
                try? await doc.reference.delete()
                if let parent {
                    try? await parent.updateData(["commentCount": FieldValue.increment(Int64(-1))])
                }
            }
        }
        try? await storage.reference().child("users/\(uid)/avatar.jpg").delete()

        if let following = try? await db.collection("users").document(uid).collection("following").getDocuments().documents {
            for doc in following {
                let target = doc.documentID
                try? await db.collection("users").document(target).collection("followers").document(uid).delete()
                try? await db.collection("users").document(target).updateData(["followerCount": FieldValue.increment(Int64(-1))])
                try? await doc.reference.delete()
            }
        }
        if let followers = try? await db.collection("users").document(uid).collection("followers").getDocuments().documents {
            for doc in followers {
                let follower = doc.documentID
                try? await db.collection("users").document(follower).collection("following").document(uid).delete()
                try? await db.collection("users").document(follower).updateData(["followingCount": FieldValue.increment(Int64(-1))])
                try? await doc.reference.delete()
            }
        }
        if let garage = try? await db.collection("users").document(uid).collection("garage").getDocuments().documents {
            for doc in garage { try? await doc.reference.delete() }
        }
        if let blocks = try? await db.collection("blockedUsers").whereField("currentUserId", isEqualTo: uid).getDocuments().documents {
            for doc in blocks { try? await doc.reference.delete() }
        }
    }

    // MARK: - Intern

    private func fetchUser(uid: String, healAdminRole: Bool) async throws -> User? {
        let docRef = db.collection("users").document(uid)
        let snapshot = try await docRef.getDocument()
        guard var data = snapshot.data() else { return nil }
        // Geburtsdatum und Altersstufe liegen im privaten Teil des eigenen Kontos.
        if uid == currentUserId, let own = try? await docRef.collection("private").document("account").getDocument().data() {
            data.merge(own) { _, value in value }
        }
        var user = User(uid: uid, data: data)
        // Eine Sperre zählt nur, wenn der Server sie jetzt bestätigt; ohne Netz entscheiden weiter die Serverregeln.
        if user.isBanned && snapshot.metadata.isFromCache {
            if let fresh = try? await docRef.getDocument(source: .server).data() {
                data.merge(fresh) { _, value in value }
                user = User(uid: uid, data: data)
            } else {
                user.isBanned = false
            }
        }

        if healAdminRole {
            let shouldBeAdmin = isAdminEmail(auth.currentUser?.email ?? "")
            if user.role != .admin && shouldBeAdmin {
                if (try? await docRef.updateData(["role": UserRole.admin.rawValue])) != nil {
                    user.role = .admin
                }
            } else if user.role == .admin && !shouldBeAdmin {
                if (try? await docRef.updateData(["role": UserRole.member.rawValue])) != nil {
                    user.role = .member
                }
            }
        }
        return user
    }
}

/// Fasst mehrere Firestore-Beobachter zu einem zusammen.
private final class CombinedListener: NSObject, ListenerRegistration {
    private let parts: [ListenerRegistration]
    init(_ parts: [ListenerRegistration]) { self.parts = parts }
    func remove() { parts.forEach { $0.remove() } }
}
