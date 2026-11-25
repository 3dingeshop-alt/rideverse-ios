import CoreLocation

/// Einmalige Standortabfrage für den Zweitaktkalender: Sie dient nur dazu, dein Bundesland vorzuwählen und Entfernungen
/// anzuzeigen. Für das Bundesland wird der Standort einmal von Apples Ortsauflösung in einen Ortsnamen übersetzt. Ohne Zustimmung bleibt „Alle Regionen“.
/// Spiegel zu Android `ZweitaktLocation.kt`.
final class ZweitaktLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocation) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last { onLocation?(location) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
