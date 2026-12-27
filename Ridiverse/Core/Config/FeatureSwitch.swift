import Foundation

/// Zentrale Schalter für Funktionen, die im Code vorhanden, aber für diese Version bewusst ausgeblendet sind.
/// Zum Einschalten nur den Wert ändern – Einstiege erscheinen dann wieder.
enum FeatureSwitch {
    /// „Vermisst“ (Fahrzeugsuche): Tab in der Werkstatt, „Als gestohlen melden“ in der Garage.
    static let vehicleSearch = true
    /// 22.12.2026: für alle freigeschaltet.
    static func vehicleSearchEnabled(for role: UserRole?) -> Bool { vehicleSearch || role == .admin }
    /// „Roller verbinden“ (Xiaomi/Ninebot per Bluetooth) in der Garage.
    static let scooterConnect = false
    /// Standort für „Alle in Deutschland“. Aus, bis der Server dafür live ist und die Datenschutzerklärung ergänzt wurde.
    static let everyoneShare = false
    /// Werbung (AdMob, Belohnungs-Anzeigen). 09.12.2026: dauerhaft aus. Betrifft nur die alten
    /// Belohnungs-Anzeigen (Hochladen, Anschau-Limit, Advent); die heutige Werbung steuern `feedAds`, `effectAds` und `listAds`.
    static let ads = false
    /// Anzeigen im Videofeed (25.12.2026 beschlossen, `FeedAdCoordinator`). Unabhängig von `ads`: Die alte Werbung vor dem Hochladen
    /// bleibt aus. Für Nutzer erscheint erst etwas, wenn Remote Config `feed_ads_enabled` auf true steht.
    static let feedAds = true
    /// Video mit Prämie vor jedem Wechsel der Profil-Animation (`EffectAdGate`). Für Nutzer erst mit Remote Config `effect_ads_enabled`.
    static let effectAds = true
    /// Kleine Anzeigen in Terminen, Clubs und Garage (`InlineAdPlace`) und „24 Stunden ohne Werbung“ (`AdFreeRow`), beschlossen am 27.12.2026.
    /// Für Nutzer erst mit Remote Config `list_ads_<platz>_enabled` bzw. `ad_free_enabled`.
    static let listAds = true
    /// Adventskalender (Profil-Karte, Einführung, Erinnerungen, Pushes) ist dauerhaft ausgeblendet.
    static let advent = false
    /// „Freunde einladen“ (Profil-Schnellzugriff, ☰-Menü, Einladungs-Links/Deeplinks). 09.12.2026: nicht
    /// mehr gebraucht (Entscheidung des Inhabers), komplett ausgeblendet. Server/Repository bleiben unberührt.
    static let invite = false
}
