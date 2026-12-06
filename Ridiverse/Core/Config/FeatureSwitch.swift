import Foundation

/// Zentrale Schalter für Funktionen, die im Code vorhanden, aber für diese Version bewusst ausgeblendet sind.
/// Zum Einschalten nur den Wert ändern – Einstiege erscheinen dann wieder.
enum FeatureSwitch {
    /// „Vermisst“ (Fahrzeugsuche): Tab in der Werkstatt, „Als gestohlen melden“ in der Garage.
    static let vehicleSearch = false
    /// „Roller verbinden“ (Xiaomi/Ninebot per Bluetooth) in der Garage.
    static let scooterConnect = false
    /// Werbung (AdMob, Belohnungs-Anzeigen). Aus, bis Händlerstatus/Gewerbe bei Apple geklärt sind.
    static let ads = false
}
