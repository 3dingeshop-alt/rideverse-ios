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

    /// Uses the language selected for this app by iOS. Declaring supported localizations in
    /// Info.plist makes this respect both the device language and the per-app language setting.
    private static var usesEnglish: Bool {
        let language = Bundle.main.preferredLocalizations.first
            ?? Locale.preferredLanguages.first
            ?? Locale.current.identifier
        return language.lowercased().hasPrefix("en")
    }

    var localizedLabel: String {
        switch self {
        case .eScooter: return "E-Scooter"
        case .moped: return "Moped"
        case .eBike: return Self.usesEnglish ? "Electric Bicycle" : "E-Fahrrad"
        case .eMotorcycle: return Self.usesEnglish ? "Electric Motorcycle" : "E-Bike"
        case .simson: return "Simson"
        }
    }

    static var allVehiclesLabel: String {
        usesEnglish ? "All" : "Alle"
    }

    static var categoriesSummary: String {
        usesEnglish
            ? "Moped · Simson · Electric Motorcycle · E-Scooter · Electric Bicycle"
            : "Moped · Simson · E-Bike · E-Scooter · E-Fahrrad"
    }
}
