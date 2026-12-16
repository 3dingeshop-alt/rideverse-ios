import Foundation
import FirebaseFunctions

/// Zustimmung zu Nutzungsbedingungen/Datenschutz (Pflicht) und Feedback-/Neuigkeiten-E-Mails (freiwillig).
/// Der Server (`legal-consent.js`) speichert Fassung und Zeitpunkt; die App liest und bestätigt nur.
struct LegalConsentState: Equatable {
    var currentVersion: String
    var acceptedVersion: String?
    var required: Bool
    var emailUpdates: Bool
    var termsURL: URL?
    var privacyURL: URL?

    init(_ data: [String: Any]) {
        currentVersion = data["currentVersion"] as? String ?? ""
        acceptedVersion = data["acceptedVersion"] as? String
        required = data["required"] as? Bool == true
        emailUpdates = data["emailUpdates"] as? Bool == true
        termsURL = (data["termsUrl"] as? String).flatMap(URL.init(string:))
        privacyURL = (data["privacyUrl"] as? String).flatMap(URL.init(string:))
    }
}

struct LegalConsentRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    private func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }

    func load() async throws -> LegalConsentState { LegalConsentState(try await call("getLegalConsent")) }

    func accept(version: String, emailUpdates: Bool) async throws -> LegalConsentState {
        LegalConsentState(try await call("acceptLegalTerms", ["termsVersion": version, "accepted": true, "emailUpdates": emailUpdates]))
    }

    func setEmailUpdates(_ enabled: Bool) async throws {
        _ = try await call("setEmailUpdates", ["enabled": enabled])
    }
}
