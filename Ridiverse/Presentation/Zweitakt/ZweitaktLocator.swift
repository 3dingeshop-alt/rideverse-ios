import CoreLocation

/// Einmalige, grobe Standortabfrage für den Zweitaktkalender (kein Tracking): Der Standort wird sofort auf 0,1 Grad gerundet
/// und dient nur als Mittelpunkt für den festen Umkreis von 100 km. Ohne Zustimmung wählt die Person eine Region.
/// Spiegel zu Android `currentLocationOnce`.
final class ZweitaktLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocation) -> Void)?
    /// Standort abgelehnt, gesperrt oder gerade nicht bestimmbar.
    var onUnavailable: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: onUnavailable?()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: onUnavailable?()
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last { onLocation?(location) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { onUnavailable?() }
}
