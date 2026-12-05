import SwiftUI
import CoreLocation

/// Ein Messpunkt für den Live-Sticker: Zeit seit Aufnahmebeginn, Tempo und Strecke.
struct RideStickerSample: Equatable {
    let time: Double
    let kmh: Int
    let km: Double

    var label: String { "\(kmh) km/h  ·  " + String(format: "%.2f km", km) }
}

/// Tempo und Strecke für den Sticker in der Kamera. Läuft nur, solange die Kamera offen und der Sticker eingeschaltet ist;
/// nichts davon wird gespeichert oder an den Server geschickt, es landet nur als Schrift im eigenen Video.
final class RideStickerTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var kmh = 0
    @Published var km: Double = 0
    @Published var denied = false
    private(set) var samples: [RideStickerSample] = []

    private let manager = CLLocationManager()
    private var last: CLLocation?
    private var recordingStart: Date?
    private var meters: Double = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
    }

    var current: RideStickerSample { RideStickerSample(time: 0, kmh: kmh, km: km) }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        last = nil
    }

    func beginRecording() {
        recordingStart = Date()
        meters = 0
        km = 0
        samples = [RideStickerSample(time: 0, kmh: kmh, km: 0)]
    }

    func endRecording() {
        recordingStart = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        denied = status == .denied || status == .restricted
        if status == .authorizedWhenInUse || status == .authorizedAlways { manager.startUpdatingLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50 else { return }
        kmh = Int((max(0, location.speed) * 3.6).rounded())
        if let recordingStart {
            // Ungenaue Sprünge im Stand zählen nicht als Strecke.
            if let last, location.speed > 0.8 { meters += location.distance(from: last) }
            km = meters / 1000
            let time = Date().timeIntervalSince(recordingStart)
            if time - (samples.last?.time ?? 0) >= 0.8 { samples.append(RideStickerSample(time: time, kmh: kmh, km: km)) }
        }
        last = location
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Darstellung des Stickers in Kamera und Bearbeitung.
struct RideStickerBadge: View {
    let sample: RideStickerSample
    var body: some View {
        Label(sample.label, systemImage: "speedometer")
            .font(.headline.monospacedDigit())
            .foregroundColor(.white)
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            .background(Color.black.opacity(0.55), in: Capsule())
    }
}
