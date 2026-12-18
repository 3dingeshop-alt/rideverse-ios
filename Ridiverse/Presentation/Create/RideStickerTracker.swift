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

/// Ausführungen unseres Tempo-Stickers.
enum RideStickerStyle: String, CaseIterable {
    case classic, tacho, neon, digital
}

/// Gewählte Ausführung und Lage (0…1 von links oben); Vorschau und fertiges Video benutzen dieselben Werte.
@MainActor final class RideStickerLook: ObservableObject {
    static let shared = RideStickerLook()
    @Published var style = RideStickerStyle(rawValue: UserDefaults.standard.string(forKey: "rideverse.tempoSticker") ?? "") ?? .classic {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "rideverse.tempoSticker") }
    }
    @Published var position = CGPoint(x: 0.5, y: 0.8)

    func next() {
        let all = RideStickerStyle.allCases
        style = all[((all.firstIndex(of: style) ?? 0) + 1) % all.count]
    }

    /// Der Sticker als Bild, passend zur Videobreite.
    func image(_ sample: RideStickerSample, videoWidth: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: RideStickerArt(sample: sample, style: style).padding(8))
        renderer.scale = videoWidth / 390
        return renderer.cgImage
    }
}

/// Feste Farben: Der Sticker liegt auf dem Video, nicht auf der App-Oberfläche.
struct RideStickerArt: View {
    let sample: RideStickerSample
    let style: RideStickerStyle

    private var kmText: String { String(format: "%.2f km", sample.km) }

    var body: some View {
        switch style {
        case .classic:
            Label(sample.label, systemImage: "speedometer").font(.headline.monospacedDigit()).foregroundColor(.white)
                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.black.opacity(0.55), in: Capsule())
        case .tacho:
            ZStack {
                Circle().fill(Color.black.opacity(0.65))
                Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135)).padding(8)
                Circle().trim(from: 0, to: 0.75 * min(1, CGFloat(sample.kmh) / 80)).stroke(Color.orange, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135)).padding(8)
                VStack(spacing: 0) {
                    Text("\(sample.kmh)").font(.system(size: 36, weight: .black, design: .rounded).monospacedDigit())
                    Text("km/h").font(.system(size: 11, weight: .bold))
                    Text(kmText).font(.system(size: 10, weight: .semibold)).opacity(0.8)
                }.foregroundColor(.white)
            }.frame(width: 118, height: 118)
        case .neon:
            VStack(spacing: 0) {
                Text("\(sample.kmh)").font(.system(size: 58, weight: .black).italic().monospacedDigit())
                Text("km/h  " + kmText).font(.system(size: 13, weight: .heavy))
            }
            .foregroundColor(.white).shadow(color: .cyan, radius: 8).shadow(color: .pink, radius: 14)
        case .digital:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%03d", sample.kmh)).font(.system(size: 34, weight: .bold, design: .monospaced))
                VStack(alignment: .leading, spacing: 0) {
                    Text("km/h").font(.system(size: 11, weight: .bold, design: .monospaced))
                    Text(kmText).font(.system(size: 11, design: .monospaced))
                }
            }
            .foregroundColor(Color(red: 0.45, green: 1.0, blue: 0.55))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color(red: 0.03, green: 0.07, blue: 0.04), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// Sticker in Kamera und Bearbeitung.
struct RideStickerBadge: View {
    let sample: RideStickerSample
    @ObservedObject private var look = RideStickerLook.shared
    var body: some View { RideStickerArt(sample: sample, style: look.style) }
}
