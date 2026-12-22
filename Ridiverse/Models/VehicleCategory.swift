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
    /// Anzeige: "Sonstiges" – z. B. ein nicht-elektrisches Mountainbike (ein
    /// elektrisches gehört zu `eBike`, das schon "Mountainbike" heißt). Neu ab Version 0.11.0:
    /// Fahrzeuge/Beiträge mit dieser Kategorie können ältere App-Versionen nicht laden – siehe
    /// VehicleCategory.kt (Android) für die gleiche, bewusste Einschränkung.
    case other = "OTHER"
    /// Tretroller für Tricks (ohne Motor). Ältere Apps sehen ihn als "Sonstiges".
    case stuntScooter = "STUNT_SCOOTER"
    case car = "CAR"
    /// Klassiker-Marken, technisch wie Simson behandelt (zweitaktbasierte DDR/Westmarken).
    /// Ältere Apps sehen sie deshalb als "Simson" statt eines unbekannten Werts.
    case zuendapp = "ZUENDAPP"
    case hercules = "HERCULES"
    case kreidler = "KREIDLER"
    case honda = "HONDA"
    /// Fahrzeuge dieser Gruppe werden zusätzlich zur echten Marke immer auch als eine der
    /// kompatiblen Basis-Kategorien geschrieben, damit ältere App-Versionen sie weiter laden.
    static let classicGroup: [VehicleCategory] = [.simson, .zuendapp, .hercules, .kreidler, .honda, .moped]
    static let electricGroup: [VehicleCategory] = [.eScooter, .eBike, .eMotorcycle]
    static let otherGroup: [VehicleCategory] = [.stuntScooter, .car]
    var isClassic: Bool { Self.classicGroup.contains(self) }
    /// Ältere Apps sehen OTHER (Auto, Stunt-Scooter) bzw. SIMSON (Klassiker-Marken); neue Apps lesen die echte
    /// Marke aus `vehicleCategoryDetail`.
    var wireValue: String {
        switch self {
        case .car, .stuntScooter: return "OTHER"
        case .zuendapp, .hercules, .kreidler, .honda: return "SIMSON"
        default: return rawValue
        }
    }
    /// Wert für Server-Aufrufe, die nur die Grundkategorien und "CAR" kennen (Fehlercode-Suche, Vermisst-Suche).
    var serverValue: String { self == .car ? rawValue : wireValue }
    /// Passt ein Katalog-Eintrag zu dieser Fahrzeugart? Einträge unter der Grundkategorie zählen mit (z. B. "Simson" für Kreidler).
    func accepts(_ entry: VehicleCategory) -> Bool { entry == self || entry.rawValue == wireValue }
    static func decode(_ data: [String: Any]) -> VehicleCategory {
        if let detail=data["vehicleCategoryDetail"] as? String, let category=VehicleCategory(rawValue:detail) { return category }
        return VehicleCategory(rawValue:data["vehicleCategory"] as? String ?? "") ?? .eScooter
    }

    var id: String { rawValue }

    /// Zu schreiben neben `vehicleCategory` (= `wireValue`), damit neue Apps die echte Marke
    /// sehen und alte Apps nur den kompatiblen Basiswert. Leer, wenn beides gleich ist.
    var detailValue: String { wireValue == rawValue ? "" : rawValue }

    var localizedLabel: String {
        switch self {
        case .eScooter: return String(localized: "vehicle_category_e_scooter")
        case .moped: return String(localized: "vehicle_category_moped")
        case .eBike: return String(localized: "vehicle_category_e_bike")
        case .eMotorcycle: return String(localized: "vehicle_category_e_motorcycle")
        case .simson: return String(localized: "vehicle_category_simson")
        case .other: return String(localized: "vehicle_category_other")
        case .stuntScooter: return featureText("Stunt-Scooter", "Stunt scooter")
        case .car: return featureText("Auto", "Car")
        case .zuendapp: return "Zündapp"
        case .hercules: return "Hercules"
        case .kreidler: return "Kreidler"
        case .honda: return "Honda"
        }
    }

    static var allVehiclesLabel: String { String(localized: "common_all") }

    static var categoriesSummary: String { String(localized: "vehicle_categories_tagline") }

    var groupLabel: String {
        if isClassic { return featureText("Klassiker", "Classics") }
        if self == .other || Self.otherGroup.contains(self) { return localizedLabel }
        return featureText("Elektrisch", "Electric")
    }
}
