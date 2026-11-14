import CoreLocation

/// Einmaliger, frischer Standort für „Standort teilen“ im Chat (kein laufendes Tracking). Gleiche
/// Grundidee wie die Freunde-Karte, aber bewusst als eigene, kleinere Version – hier reicht ein
/// einzelner Abruf ohne Hintergrunddienst. Spiegelt core/location/CurrentLocationOnce.kt (Android).
@MainActor final class CurrentLocationOnce: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// nil, wenn abgelehnt oder kein Standort ermittelbar war.
    func fetch() async -> CLLocation? {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            // Warten auf die Antwort des Systemdialogs, bevor wir es versuchen.
            return await withCheckedContinuation { continuation in
                self.continuation = continuation
            }
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        } else if manager.authorizationStatus != .notDetermined {
            continuation?.resume(returning: nil)
            continuation = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        continuation?.resume(returning: locations.last)
        continuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}
