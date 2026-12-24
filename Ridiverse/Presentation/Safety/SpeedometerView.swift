import SwiftUI
import CoreLocation

/// Live-Tacho über GPS. Zeigt die aktuelle Geschwindigkeit in km/h, solange die Ansicht sichtbar ist.
/// Nur lokal (kein Server, keine Speicherung). Ohne Standortfreigabe erscheint ein Knopf zum Freigeben.
/// Entspricht der Android-Seite (`SpeedometerCard`). Standort-Updates werden bei `onDisappear` gestoppt.
@MainActor final class GpsSpeedModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var speedKmh: Double?
    @Published var authorized = false
    private let manager = CLLocationManager()
    /// Die Ansicht ist zu sehen. iOS meldet die Berechtigung auch von sich aus; dann darf das GPS nicht ungefragt anlaufen.
    private var wanted = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        authorized = isAuthorized(manager.authorizationStatus)
    }

    func start() {
        wanted = true
        let status = manager.authorizationStatus
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        authorized = isAuthorized(status)
        if authorized { manager.startUpdatingLocation() }
    }

    func stop() { wanted = false; manager.stopUpdatingLocation() }

    private func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        // Negative Geschwindigkeit = ungültiger Wert; dann letzten Stand behalten.
        if location.speed >= 0 { speedKmh = max(0, location.speed * 3.6) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorized = isAuthorized(manager.authorizationStatus)
        if authorized && wanted { manager.startUpdatingLocation() }
    }
}

struct SpeedometerView: View {
    @StateObject private var model = GpsSpeedModel()
    @Environment(\.rvPageVisible) private var pageVisible

    var body: some View {
        RVGroup {
            VStack(spacing: 6) {
                Text(featureText("Tacho (GPS)", "Speedometer (GPS)")).font(.footnote).foregroundColor(AppColor.textSecondary)
                if !model.authorized {
                    Text("– km/h").font(.system(size: 56, weight: .black)).foregroundColor(AppColor.textPrimary)
                    Text(featureText("Für die Geschwindigkeit brauchen wir deinen Standort. Er bleibt auf dem Gerät.", "We need your location for the speed. It stays on your device."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Standort freigeben", "Allow location"))) { model.start() }
                } else {
                    Text(model.speedKmh == nil ? "– km/h" : String(format: "%.0f km/h", model.speedKmh!))
                        .font(.system(size: 56, weight: .black)).foregroundColor(AppColor.textPrimary)
                    Text(model.speedKmh == nil ? featureText("Warte auf GPS-Signal …", "Waiting for GPS signal …") : featureText("Aktuelle Geschwindigkeit", "Current speed"))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 20).padding(.horizontal, 16)
        }
        .onAppear { if pageVisible { model.start() } }
        .onDisappear { model.stop() }
        // Beim Tabwechsel bleibt die Seite erhalten; ohne dies liefe das genaue GPS weiter.
        .onChange(of: pageVisible) { visible in if visible { model.start() } else { model.stop() } }
    }
}
