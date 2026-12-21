import Foundation

/// Persönliche Hauptschalter dieses Geräts (21.12.2026): SOS-Funktion und Standort lassen sich ganz ausschalten.
/// Standard ist „an“. Der Server bleibt maßgeblich für Rechte und Kontingente; die Schalter verhindern nur, dass diese App
/// auf diesem Gerät die Funktion startet bzw. den Standort abfragt.
enum AppSwitches {
    static let sosKey = "rideverse.switch.sos"
    static let locationKey = "rideverse.switch.location"

    /// SOS-Knopf, automatische Fahrterkennung und Sturzerkennung.
    static var sosEnabled: Bool { UserDefaults.standard.object(forKey: sosKey) as? Bool ?? true }
    /// Standortabfragen der App (Karte, Tankstellen, Zweitakt-Umkreis, Tempo, Vermisst, Live-Teilen, Fahrterkennung).
    /// Ausnahme: Ein ausgelöstes SOS bleibt möglich und nutzt dann keinen frischen Standort.
    static var locationEnabled: Bool { UserDefaults.standard.object(forKey: locationKey) as? Bool ?? true }
    static let locationOffText = featureText("Der Standort ist in RideVerse ausgeschaltet (SOS einrichten → Standort).",
                                             "Location is switched off in RideVerse (Set up SOS → Location).")
}
