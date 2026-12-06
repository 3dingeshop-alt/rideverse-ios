import AuthenticationServices
import CryptoKit
import FirebaseAuth
import UIKit

/// Hilfen für „Mit Apple fortfahren“ (App-Store-Richtlinie 4.8). Die Anmeldung läuft wie bei Google über Firebase Auth
/// (`OAuthProvider.appleCredential`); die Entscheidung über Konto und Rechte trifft weiter die Firebase-UID.
enum AppleSignInNonce {
    /// Zufälliger Einmalwert (Schutz vor Wiederverwendung des Apple-Tokens). Apple bekommt nur den SHA-256-Wert.
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { continue }
            for byte in bytes where result.count < length && Int(byte) < charset.count * (256 / charset.count) {
                result.append(charset[Int(byte) % charset.count])
            }
        }
        return result
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Ergebnis einer Apple-Anmeldung: Firebase-Zugangsdaten, Name (nur beim ersten Mal von Apple geliefert) und Autorisierungscode.
struct AppleSignInResult {
    let credential: AuthCredential
    let fullName: String
    let authorizationCode: String?
}

enum AppleSignInError: LocalizedError {
    case missingToken, cancelled
    var errorDescription: String? {
        switch self {
        case .missingToken: return featureText("Apple hat kein Anmeldetoken geliefert. Bitte versuche es erneut.", "Apple did not return a sign-in token. Please try again.")
        case .cancelled: return nil
        }
    }
}

extension AppleSignInResult {
    /// Wertet die Antwort des Apple-Anmeldefensters aus. `rawNonce` ist der Wert, dessen SHA-256 in der Anfrage stand.
    static func make(from authorization: ASAuthorization, rawNonce: String) throws -> AppleSignInResult {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = apple.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
            throw AppleSignInError.missingToken
        }
        let credential = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: apple.fullName)
        let name = [apple.fullName?.givenName, apple.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
        let code = apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        return AppleSignInResult(credential: credential, fullName: name, authorizationCode: code)
    }
}

/// Fordert eine frische Apple-Anmeldung an (ohne Schaltfläche), z. B. beim Löschen des Kontos: Apple verlangt dann das Widerrufen
/// des Tokens (Richtlinie 5.1.1(v)); dafür wird ein frischer Autorisierungscode gebraucht.
@MainActor
final class AppleReauthenticator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<AppleSignInResult, Error>?
    private var rawNonce = ""

    func authenticate() async throws -> AppleSignInResult {
        rawNonce = AppleSignInNonce.random()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.nonce = AppleSignInNonce.sha256(rawNonce)
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        do { continuation?.resume(returning: try AppleSignInResult.make(from: authorization, rawNonce: rawNonce)) }
        catch { continuation?.resume(throwing: error) }
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        continuation?.resume(throwing: cancelled ? AppleSignInError.cancelled : error)
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        AdService.topViewController()?.view.window ?? ASPresentationAnchor()
    }
}
