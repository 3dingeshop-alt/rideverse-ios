import SwiftUI
import FirebaseFirestore

/// Animationen über dem Profilrahmen. Welche jemand trägt, steht in `users/{uid}.avatarEffect` (schreibt nur der Server).
/// Unbekannte Kennungen (neuere App-Version) werden still ignoriert. Kennungen wie in `functions/avatar-effects.js`.
enum AvatarEffect: String, CaseIterable, Identifiable {
    case polar, confetti, glow, orbit, sparks, speed
    case comet, tacho, lightning, stardust, snow, hearts, pulse
    case newyear2627
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glow: return featureText("Leuchtring", "Glow ring")
        case .orbit: return "Orbit"
        case .sparks: return featureText("Funken", "Sparks")
        case .speed: return "Speed"
        case .polar: return featureText("Polarlicht", "Northern lights")
        case .confetti: return featureText("Konfetti", "Confetti")
        case .comet: return featureText("Komet", "Comet")
        case .tacho: return featureText("Drehzahl", "Rev counter")
        case .lightning: return featureText("Blitze", "Lightning")
        case .stardust: return featureText("Sternenstaub", "Stardust")
        case .snow: return featureText("Schnee", "Snow")
        case .hearts: return featureText("Herzen", "Hearts")
        case .pulse: return "Radar"
        case .newyear2627: return "2026 → 2027"
        }
    }
}

/// Einmal je Konto laden, damit Listen und Videos nicht ständig nachfragen.
@MainActor final class AvatarEffectStore: ObservableObject {
    static let shared = AvatarEffectStore()
    private static let key = "rideverse.avatarEffects"
    /// Zuletzt bekannte Auswahl je Konto, damit sie direkt nach dem App-Start wieder da ist.
    @Published private var effects: [String: String] = UserDefaults.standard.dictionary(forKey: "rideverse.avatarEffects") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(effects, forKey: Self.key) }
    }
    /// Wann ein Konto zuletzt geladen wurde. Nach `maxAge` wird beim nächsten Anzeigen neu gefragt,
    /// damit Animationen anderer ohne App-Neustart erscheinen.
    private var loadedAt: [String: Date] = [:]
    private static let maxAge: TimeInterval = 60
    /// Vorübergehend (Testbau): letzter Ladefehler je Konto für die Diagnosezeile im Profil.
    private(set) var errors: [String: String] = [:]

    func effect(_ uid: String) -> AvatarEffect? { effects[uid].flatMap(AvatarEffect.init) }
    func value(_ uid: String) -> String { effects[uid] ?? "" }
    func set(_ uid: String, _ value: String) { effects[uid] = value; loadedAt[uid] = Date() }
    func load(_ uid: String) async {
        guard !uid.isEmpty, loadedAt[uid].map({ Date().timeIntervalSince($0) > Self.maxAge }) ?? true else { return }
        loadedAt[uid] = Date()
        // Fehlschlag (kein Netz, Anmeldung noch nicht fertig): beim nächsten Anzeigen erneut versuchen.
        let data: [String: Any]
        do {
            guard let found = try await Firestore.firestore().collection("users").document(uid).getDocument(source: .server).data() else {
                errors[uid] = "kein Dokument"
                loadedAt[uid] = nil
                return
            }
            data = found
            errors[uid] = nil
        } catch {
            errors[uid] = error.localizedDescription
            loadedAt[uid] = nil
            objectWillChange.send()
            return
        }
        let value = data["avatarEffect"] as? String ?? ""
        if effects[uid] != value { effects[uid] = value }
    }
}

struct AvatarEffectOverlay: View {
    let uid: String
    let size: CGFloat
    @ObservedObject private var store = AvatarEffectStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let effect = store.effect(uid) { AvatarEffectView(effect: effect, size: size) }
        }
        .allowsHitTesting(false)
        .task(id: uid) { await store.load(uid) }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await store.load(uid) } } }
    }
}

/// Bewegt sich überall, wo man es sieht (Wunsch des Inhabers, 22.12.2026), klein mit weniger Bildern pro Sekunde.
/// Still steht es nur auf unsichtbaren Seiten, im Stromsparmodus, bei stark überhitztem iPhone und bei „Bewegung reduzieren“.
struct AvatarEffectView: View {
    let effect: AvatarEffect
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rvPageVisible) private var pageVisible
    @ObservedObject private var energy = EnergySaver.shared
    @State private var onScreen = false
    /// Die Bewegung läuft vom gezeigten Bild aus weiter; ein Sprung zur Uhrzeit sah beim Öffnen wie ein Flackern aus.
    @State private var base = Self.stillTime
    @State private var since: Date?

    /// Zeitpunkt des Standbilds: Bei jeder Animation ist hier etwas zu sehen (bei „2026 → 2027“ steht die 27).
    private static let stillTime: Double = 3.7
    private var moving: Bool { onScreen && pageVisible && !reduceMotion && !energy.active }
    /// Bilder pro Sekunde nach Größe; auf einem heißen iPhone weniger, aber nie Stillstand.
    private var interval: Double {
        let frames: Double = size > 60 ? 30 : (size > 40 ? 20 : 15)
        return 1.0 / (energy.warm ? max(10, frames / 2) : frames)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: !moving)) { context in
            let time: Double = clock(context.date)
            if effect == .newyear2627 {
                NewYearAvatarEffect(size: size, time: time)
            } else {
                canvas(time)
            }
        }
        .frame(width: size, height: size)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .onChange(of: moving) { runs in
            if runs { since = Date(); return }
            // Nur weggeblättert: später an derselben Stelle weiter. Sonst steht das Standbild.
            base = onScreen && pageVisible ? Self.stillTime : clock(Date())
            since = nil
        }
        .accessibilityHidden(true)
    }

    private func clock(_ date: Date) -> Double {
        (base + max(0, since.map { date.timeIntervalSince($0) } ?? 0)).truncatingRemainder(dividingBy: 7200)
    }

    /// Die Fläche ist größer als das Bild, damit Teile außerhalb des Rahmens nicht abgeschnitten werden.
    private func canvas(_ time: Double) -> some View {
        Canvas { context, area in
            let painter = AvatarEffectPainter(context: context, center: CGPoint(x: area.width / 2, y: area.height / 2), size: size, time: CGFloat(time))
            painter.draw(effect)
        }
        .frame(width: size * 1.8, height: size * 1.8)
    }
}

/// Vorübergehend (Testbau, nur Admin): zeigt, was für die Animation eines Kontos angekommen ist.
struct AvatarEffectDiagnosis: View {
    let uid: String
    @ObservedObject private var store = AvatarEffectStore.shared

    var body: some View {
        Text("Diagnose: wert=\(store.value(uid)) erkannt=\(store.effect(uid) == nil ? "nein" : "ja") fehler=\(store.errors[uid] ?? "-")")
            .font(.caption2).foregroundColor(AppColor.textSecondary)
    }
}
