import CoreLocation

/// Einmalige, grobe Standortabfrage für den Zweitaktkalender (kein Tracking): Der Standort wird sofort auf 0,1 Grad gerundet
/// und dient nur als Mittelpunkt für den festen Umkreis von 100 km. Ohne Zustimmung wählt die Person eine Region.
/// Spiegel zu Android `currentLocationOnce`.
final class ZweitaktLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocation) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        guard AppSwitches.locationEnabled else { return }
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
