import UIKit
import CryptoKit
import CoreLocation

/// Prüfwerte für das Einladen (Missbrauchsschutz, damit nicht ein Gerät mit mehreren Konten Plus sammelt). Spiegel zu Android `InviteDeviceSignals`:
/// - Gerätekennung: SHA-256 der Hersteller-Kennung (`identifierForVendor`). Die Kennung selbst verlässt das Gerät nie; der Server hasht den Wert noch einmal.
/// - Standortfeld: nur wenn die Standort-Freigabe ohnehin schon erteilt ist (es wird nichts abgefragt). Der letzte bekannte Standort wird
///   auf drei Nachkommastellen (≈ 100 m) gerundet; der Server speichert nur einen Hash davon, nie die Koordinaten.
enum InviteDeviceSignals {
    private static let maxLocationAge: TimeInterval = 12 * 60 * 60

    /// SHA-256 (hex) der Hersteller-Kennung dieses Geräts, oder nil, wenn sie nicht lesbar ist.
    static func deviceHash() -> String? {
        guard let id = UIDevice.current.identifierForVendor?.uuidString else { return nil }
        let digest = SHA256.hash(data: Data("rideverse-invite:\(id)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Standortfeld „lat:lon“ (gerundet) oder nil ohne Freigabe bzw. ohne bekannten Standort.
    @MainActor static func locationCell() -> String? {
        let manager = CLLocationManager()
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways,
              let location = manager.location, abs(location.timestamp.timeIntervalSinceNow) <= maxLocationAge else { return nil }
        return String(format: "%.3f:%.3f", locale: Locale(identifier: "en_US_POSIX"), location.coordinate.latitude, location.coordinate.longitude)
    }
}
