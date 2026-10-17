import Foundation

/// Spiegelt data/model/AgeMode.kt. KIDS/SELECT/PRO steuern Content-Sichtbarkeit und
/// Registrierungs-Mindestalter – die eigentliche Altersprüfung passiert bereits bei der
/// Registrierung (AuthViewModel), dieses Feld ist nur das gespeicherte Ergebnis.
enum AgeMode: String, Codable {
    case kids = "KIDS"
    case select = "SELECT"
    case pro = "PRO"

    static let minRegistrationAge = 12
    static let selectMinAge = 14
    static let proMinAge = 18

    /// Spiegelt AgeMode.kt `fromAge`: liefert nil, wenn das Alter unter der
    /// Mindestregistrierungsgrenze liegt.
    static func fromAge(_ age: Int) -> AgeMode? {
        if age < minRegistrationAge { return nil }
        if age < selectMinAge { return .kids }
        if age < proMinAge { return .select }
        return .pro
    }
}
