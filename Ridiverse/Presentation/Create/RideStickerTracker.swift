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

    /// Bei weiteren Abschnitten zählt die Strecke weiter.
    func beginRecording(continuing: Bool) {
        recordingStart = Date()
        if !continuing { meters = 0 }
        km = meters / 1000
        samples = [RideStickerSample(time: 0, kmh: kmh, km: km)]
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
    case classic, tacho, neon, digital, schild, balken
    var title: String {
        switch self {
        case .classic: return featureText("Schlicht", "Simple")
        case .tacho: return featureText("Tacho", "Gauge")
        case .neon: return "Neon"
        case .digital: return "Digital"
        case .schild: return featureText("Schild", "Road sign")
        case .balken: return featureText("Balken", "Bar")
        }
    }
}

/// Gewählte Ausführung und Lage (0…1 von links oben); Vorschau und fertiges Video benutzen dieselben Werte.
@MainActor final class RideStickerLook: ObservableObject {
    static let shared = RideStickerLook()
    @Published var style = RideStickerStyle(rawValue: UserDefaults.standard.string(forKey: "rideverse.tempoSticker") ?? "") ?? .classic {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "rideverse.tempoSticker") }
    }
    @Published var position = CGPoint(x: 0.5, y: 0.8)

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

    // Feste Farben statt Systemfarben: Systemrot/-grün/-orange ändern sich je nach Fenster (Sheet halbhoch oder voll) und
    // wirkten im halbhohen Auswahlfenster rosa. Der Sticker soll überall gleich aussehen.
    private static let signRed = Color(red: 0.86, green: 0.08, blue: 0.10)
    private static let barGreen = Color(red: 0.20, green: 0.78, blue: 0.35)
    private static let barOrange = Color(red: 1.0, green: 0.58, blue: 0.0)

    var body: some View {
        switch style {
        case .classic:
            Label(sample.label, systemImage: "speedometer").font(.headline.monospacedDigit()).foregroundColor(.white)
                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.black.opacity(0.55), in: Capsule())
        case .tacho:
            ZStack {
                Circle().fill(Color.black.opacity(0.65))
                Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135)).padding(8)
                Circle().trim(from: 0, to: 0.75 * min(1, CGFloat(sample.kmh) / 80)).stroke(Self.barOrange, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(135)).padding(8)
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
        case .schild:
            VStack(spacing: 4) {
                ZStack {
                    Circle().fill(Color.white)
                    Circle().stroke(Self.signRed, lineWidth: 10).padding(5)
                    Text("\(sample.kmh)").font(.system(size: 36, weight: .black).monospacedDigit()).foregroundColor(.black)
                }.frame(width: 96, height: 96)
                Text(kmText).font(.system(size: 12, weight: .heavy)).foregroundColor(.black)
                    .padding(.horizontal, 8).padding(.vertical, 2).background(Color.white, in: Capsule())
            }
        case .balken:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(sample.kmh)").font(.system(size: 30, weight: .black, design: .rounded).monospacedDigit())
                    Text("km/h").font(.system(size: 12, weight: .bold))
                    Spacer(minLength: 0)
                    Text(kmText).font(.system(size: 12, weight: .semibold))
                }
                HStack(spacing: 3) {
                    ForEach(0..<12, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(sample.kmh > index * 6 ? (index < 8 ? Self.barGreen : Self.barOrange) : Color.white.opacity(0.25))
                            .frame(height: 8 + CGFloat(index))
                    }
                }
            }
            .foregroundColor(.white).frame(width: 190)
            .padding(12).background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// Sticker in Kamera und Bearbeitung.
struct RideStickerBadge: View {
    let sample: RideStickerSample
    @ObservedObject private var look = RideStickerLook.shared
    var body: some View { RideStickerArt(sample: sample, style: look.style) }
}

/// Auswahlfenster beim Tippen auf „Tempo“.
struct RideStickerSheet: View {
    let active: Bool
    let onPick: () -> Void
    let onOff: () -> Void
    @ObservedObject private var look = RideStickerLook.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: RVSpacing.m), GridItem(.flexible())], spacing: RVSpacing.m) {
                    ForEach(RideStickerStyle.allCases, id: \.self) { style in
                        Button {
                            look.style = style
                            onPick()
                            dismiss()
                        } label: {
                            VStack(spacing: RVSpacing.s) {
                                // Fester dunkler Grund: Die Sticker liegen später auf dem Video.
                                // Die Fläche bestimmt die Größe; der Sticker liegt nur darauf und kann die Spalte nicht verbreitern.
                                Color(white: 0.25)
                                    .frame(height: 110)
                                    .overlay {
                                        RideStickerArt(sample: RideStickerSample(time: 0, kmh: 42, km: 3.2), style: style)
                                            .fixedSize().scaleEffect(0.7)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m))
                                    .overlay(RoundedRectangle(cornerRadius: RVRadius.m).stroke(active && look.style == style ? AppColor.accent : .clear, lineWidth: 3))
                                Text(style.title).font(.footnote.weight(.bold)).foregroundColor(AppColor.textPrimary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(RVSpacing.l)
                if active {
                    Button(featureText("Tempo ausschalten", "Turn speed off"), role: .destructive) { onOff(); dismiss() }
                        .padding(.bottom, RVSpacing.l)
                }
            }
            .background(RVBackdrop())
            .navigationTitle(featureText("Tempo-Sticker", "Speed sticker")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
