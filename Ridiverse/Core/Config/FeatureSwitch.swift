import Foundation

/// Zentrale Schalter für Funktionen, die im Code vorhanden, aber für diese Version bewusst ausgeblendet sind.
/// Zum Einschalten nur den Wert ändern – Einstiege erscheinen dann wieder.
enum FeatureSwitch {
    /// „Vermisst“ (Fahrzeugsuche): Tab in der Werkstatt, „Als gestohlen melden“ in der Garage.
    static let vehicleSearch = false
    /// 20.12.2026: „Vermisst“ ist für alle aus, aber für Admin-Konten sichtbar (zum Ansehen und Prüfen vor der Freigabe).
    static func vehicleSearchEnabled(for role: UserRole?) -> Bool { vehicleSearch || role == .admin }
    /// „Roller verbinden“ (Xiaomi/Ninebot per Bluetooth) in der Garage.
    static let scooterConnect = false
    /// Werbung (AdMob, Belohnungs-Anzeigen). 09.12.2026: dauerhaft aus – in der App wird nichts mehr verkauft
    /// und keine Werbung mehr gezeigt, Finanzierung läuft nur noch über freiwillige Spenden auf der Webseite.
    static let ads = false
    /// Adventskalender (Profil-Karte, Einführung, Erinnerungen, Pushes) ist dauerhaft ausgeblendet.
    static let advent = false
    /// „Freunde einladen“ (Profil-Schnellzugriff, ☰-Menü, Einladungs-Links/Deeplinks). 09.12.2026: nicht
    /// mehr gebraucht (Entscheidung des Inhabers), komplett ausgeblendet. Server/Repository bleiben unberührt.
    static let invite = false
}
