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
    /// Anzeige: "Sonstiges" – z. B. Stuntscooter oder ein nicht-elektrisches Mountainbike (ein
    /// elektrisches gehört zu `eBike`, das schon "Mountainbike" heißt). Neu ab Version 0.11.0:
    /// Fahrzeuge/Beiträge mit dieser Kategorie können ältere App-Versionen nicht laden – siehe
    /// VehicleCategory.kt (Android) für die gleiche, bewusste Einschränkung.
    case other = "OTHER"
    case car = "CAR"
    /// Older apps see OTHER; current apps use the compatible detail field.
    var wireValue: String { self == .car ? "OTHER" : rawValue }
    static func decode(_ data: [String: Any]) -> VehicleCategory {
        if let detail=data["vehicleCategoryDetail"] as? String, let category=VehicleCategory(rawValue:detail) { return category }
        return VehicleCategory(rawValue:data["vehicleCategory"] as? String ?? "") ?? .eScooter
    }

    var id: String { rawValue }

    var localizedLabel: String {
        switch self {
        case .eScooter: return String(localized: "vehicle_category_e_scooter")
        case .moped: return String(localized: "vehicle_category_moped")
        case .eBike: return String(localized: "vehicle_category_e_bike")
        case .eMotorcycle: return String(localized: "vehicle_category_e_motorcycle")
        case .simson: return String(localized: "vehicle_category_simson")
        case .other: return String(localized: "vehicle_category_other")
        case .car: return featureText("Auto", "Car")
        }
    }

    static var allVehiclesLabel: String { String(localized: "common_all") }

    static var categoriesSummary: String { String(localized: "vehicle_categories_tagline") }
}
