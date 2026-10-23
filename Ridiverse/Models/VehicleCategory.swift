import Foundation

/// Fahrzeug-Kategorie – zieht sich durch die ganze App (Profil, Feed, Garage, Shop,
/// Reparatur-DB). Spiegelt 1:1 das Android-Pendant (data/model/VehicleCategory.kt), damit beide
/// Plattformen dieselben Firestore-Dokumente lesen/schreiben können.
enum VehicleCategory: String, Codable, CaseIterable, Identifiable {
    case moped = "MOPED"
    case simson = "SIMSON"
    case eMotorcycle = "E_MOTORCYCLE"
    case eScooter = "E_SCOOTER"
    case eBike = "E_BIKE"

    var id: String { rawValue }

    var localizedLabel: String {
        let english = Locale.current.languageCode == "en"
        switch self {
        case .eScooter: return "E-Scooter"
        case .moped: return "Moped"
        case .eBike: return english ? "Electric Bicycle" : "E-Fahrrad"
        case .eMotorcycle: return english ? "Electric Motorcycle" : "E-Bike"
        case .simson: return "Simson"
        }
    }

    static var allVehiclesLabel: String {
        Locale.current.languageCode == "en" ? "All" : "Alle"
    }

    static var categoriesSummary: String {
        Locale.current.languageCode == "en"
            ? "Moped · Simson · Electric Motorcycle · E-Scooter · Electric Bicycle"
            : "Moped · Simson · E-Bike · E-Scooter · E-Fahrrad"
    }
}
