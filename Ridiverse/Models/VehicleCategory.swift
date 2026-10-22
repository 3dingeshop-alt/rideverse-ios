import Foundation

/// Fahrzeug-Kategorie – zieht sich durch die ganze App (Profil, Feed, Garage, Shop,
/// Reparatur-DB). Spiegelt 1:1 das Android-Pendant (data/model/VehicleCategory.kt), damit beide
/// Plattformen dieselben Firestore-Dokumente lesen/schreiben können.
enum VehicleCategory: String, Codable, CaseIterable, Identifiable {
    case eScooter = "E_SCOOTER"
    case moped = "MOPED"
    case eBike = "E_BIKE"
    case eMotorcycle = "E_MOTORCYCLE"
    case simson = "SIMSON"

    var id: String { rawValue }

    var germanLabel: String {
        switch self {
        case .eScooter: return "E-Scooter"
        case .moped: return "Moped"
        case .eBike: return "E-Bike"
        case .eMotorcycle: return "E-Motorrad"
        case .simson: return "Simson"
        }
    }
}
