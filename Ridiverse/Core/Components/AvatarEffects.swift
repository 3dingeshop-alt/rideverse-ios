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
    private var requested = Set<String>()

    func effect(_ uid: String) -> AvatarEffect? { effects[uid].flatMap(AvatarEffect.init) }
    func value(_ uid: String) -> String { effects[uid] ?? "" }
    func set(_ uid: String, _ value: String) { effects[uid] = value; requested.insert(uid) }
    func load(_ uid: String) async {
        guard !uid.isEmpty, requested.insert(uid).inserted else { return }
        // Fehlschlag (kein Netz, Anmeldung noch nicht fertig): beim nächsten Anzeigen erneut versuchen.
        guard let doc = try? await Firestore.firestore().collection("users").document(uid).getDocument(), let data = doc.data() else {
            requested.remove(uid)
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

    var body: some View {
        Group {
            if let effect = store.effect(uid) { AvatarEffectView(effect: effect, size: size) }
        }
        .allowsHitTesting(false)
        .task(id: uid) { await store.load(uid) }
    }
}

struct AvatarEffectView: View {
    let effect: AvatarEffect
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time: Double = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7200)
            if effect == .newyear2627 {
                NewYearAvatarEffect(size: size, time: time)
            } else {
                canvas(time)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
