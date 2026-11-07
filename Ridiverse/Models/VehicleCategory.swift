import Foundation

/// Fahrzeug-Kategorie – zieht sich durch die ganze App (Profil, Feed, Garage, Shop,
/// Reparatur-DB). Spiegelt 1:1 das Android-Pendant (data/model/VehicleCategory.kt), damit beide
/// Plattformen dieselben Firestore-Dokumente lesen/schreiben können.
enum VehicleCategory: String, Codable, CaseIterable, Identifiable {
    case moped = "MOPED"
    case simson = "SIMSON"
    /// Anzeige: "Bike" (früher "E-Bike"); Schlüssel unverändert.
    case eMotorcycle = "E_MOTORCYCLE"
    case eScooter = "E_SCOOTER"
    /// Anzeige: "Mountainbike" (ersetzt "E-Fahrrad"). Schlüssel bleibt `E_BIKE`, damit ältere
    /// App-Versionen neue Beiträge weiter lesen können und bestehende Daten mitwandern.
    case eBike = "E_BIKE"

    var id: String { rawValue }

    var localizedLabel: String {
        switch self {
        case .eScooter: return String(localized: "vehicle_category_e_scooter")
        case .moped: return String(localized: "vehicle_category_moped")
        case .eBike: return String(localized: "vehicle_category_e_bike")
        case .eMotorcycle: return String(localized: "vehicle_category_e_motorcycle")
        case .simson: return String(localized: "vehicle_category_simson")
        }
    }

    static var allVehiclesLabel: String { String(localized: "common_all") }

    static var categoriesSummary: String { String(localized: "vehicle_categories_tagline") }
}
