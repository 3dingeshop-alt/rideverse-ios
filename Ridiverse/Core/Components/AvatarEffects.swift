import SwiftUI
import FirebaseFirestore
import FirebaseFunctions

/// Animationen über dem Profilrahmen. Welche jemand trägt, steht in `users/{uid}.avatarEffect` (schreibt nur der Server).
enum AvatarEffect: String, CaseIterable, Identifiable {
    case glow, orbit, sparks, speed, flames, polar, confetti, newyear2627
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glow: return featureText("Leuchtring", "Glow ring")
        case .orbit: return "Orbit"
        case .sparks: return featureText("Funken", "Sparks")
        case .speed: return "Speed"
        case .flames: return featureText("Flammen", "Flames")
        case .polar: return featureText("Polarlicht", "Northern lights")
        case .confetti: return featureText("Konfetti", "Confetti")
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
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack {
                switch effect {
                case .glow: glow(time)
                case .orbit: orbit(time, colors: [AppColor.accent, .white], count: 3)
                case .sparks: sparks(time, colors: [.yellow, .orange])
                case .speed: speed(time)
                case .flames: flames(time)
                case .polar: polar(time)
                case .confetti: confetti(time)
                case .newyear2627: NewYearAvatarEffect(size: size, time: time)
                }
            }
        }
        .frame(width: size, height: size)
    }

    private func glow(_ time: Double) -> some View {
        Circle().stroke(AngularGradient(colors: [AppColor.accent, .purple, .pink, AppColor.accent], center: .center), lineWidth: max(2, size * 0.06))
            .frame(width: size * 1.12, height: size * 1.12)
            .rotationEffect(.degrees(time * 90))
            .shadow(color: AppColor.accent.opacity(0.5 + 0.4 * sin(time * 3)), radius: size * 0.12)
    }

    // Rechnungen in eigenen Schritten mit festen Typen: Als ein Ausdruck prüft Swift sie zu langsam.
    private func orbit(_ time: Double, colors: [Color], count: Int) -> some View {
        ForEach(0..<count, id: \.self) { index in orbitDot(index, time: time, colors: colors, count: count) }
    }

    private func orbitDot(_ index: Int, time: Double, colors: [Color], count: Int) -> some View {
        let step: Double = 2 * Double.pi / Double(count)
        let angle: Double = time * 2 + Double(index) * step
        let radius: CGFloat = size * 0.58
        let dot: CGFloat = size * 0.11
        let x: CGFloat = CGFloat(cos(angle)) * radius
        let y: CGFloat = CGFloat(sin(angle)) * radius
        return Circle().fill(colors[index % colors.count]).frame(width: dot, height: dot)
            .shadow(color: colors[0], radius: 4).offset(x: x, y: y)
    }

    private func sparks(_ time: Double, colors: [Color]) -> some View {
        ForEach(0..<9, id: \.self) { index in spark(index, time: time, colors: colors) }
    }

    private func spark(_ index: Int, time: Double, colors: [Color]) -> some View {
        let shifted: Double = time * 0.7 + Double(index) * 0.137
        let phase: Double = shifted.truncatingRemainder(dividingBy: 1)
        let angle: Double = Double(index) * 0.698 + time * 0.3
        let radius: CGFloat = size * CGFloat(0.48 + phase * 0.25)
        let x: CGFloat = CGFloat(cos(angle)) * radius
        let y: CGFloat = CGFloat(sin(angle)) * radius
        return Image(systemName: "sparkle").font(.system(size: size * 0.16))
            .foregroundColor(colors[index % colors.count]).opacity(1 - phase).offset(x: x, y: y)
    }

    private func speed(_ time: Double) -> some View {
        ForEach(0..<3, id: \.self) { index in speedArc(index, time: time) }
    }

    private func speedArc(_ index: Int, time: Double) -> some View {
        let color: Color = index == 1 ? Color.white : AppColor.accent
        let stroke = StrokeStyle(lineWidth: max(2, size * 0.04), lineCap: .round)
        let diameter: CGFloat = size * CGFloat(1.08 + Double(index) * 0.08)
        let degrees: Double = time * (260 - Double(index) * 50) + Double(index) * 120
        return Circle().trim(from: 0, to: 0.22).stroke(color, style: stroke)
            .frame(width: diameter, height: diameter).rotationEffect(.degrees(degrees))
    }

    private func flames(_ time: Double) -> some View {
        ForEach(0..<12, id: \.self) { index in flame(index, time: time) }
    }

    private func flame(_ index: Int, time: Double) -> some View {
        let angle: Double = Double(index) * 0.5236
        let flicker: Double = 0.5 + 0.5 * sin(time * 9 + Double(index) * 1.7)
        let radius: CGFloat = size * CGFloat(0.55 + flicker * 0.05)
        return Image(systemName: "flame.fill").font(.system(size: size * CGFloat(0.13 + flicker * 0.07)))
            .foregroundColor(index % 2 == 0 ? .orange : .red)
            .offset(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
            .shadow(color: .orange.opacity(0.8), radius: size * 0.05)
    }

    private func polar(_ time: Double) -> some View {
        ForEach(0..<3, id: \.self) { index in polarRing(index, time: time) }
    }

    private func polarRing(_ index: Int, time: Double) -> some View {
        let gradient = AngularGradient(colors: [.clear, .green, .cyan, .purple, .clear], center: .center)
        let diameter: CGFloat = size * CGFloat(1.08 + Double(index) * 0.07)
        let degrees: Double = time * (40 + Double(index) * 25) * (index == 1 ? -1 : 1)
        return Circle().stroke(gradient, lineWidth: max(2, size * 0.05))
            .frame(width: diameter, height: diameter)
            .rotationEffect(.degrees(degrees)).blur(radius: size * 0.012)
    }

    private func confetti(_ time: Double) -> some View {
        ForEach(0..<14, id: \.self) { index in confettiPiece(index, time: time) }
    }

    private func confettiPiece(_ index: Int, time: Double) -> some View {
        let colors: [Color] = [.yellow, .pink, .cyan, .green, .white]
        let phase: Double = (time * 0.45 + Double(index) * 0.271).truncatingRemainder(dividingBy: 1)
        let column: Double = (Double(index) * 0.618).truncatingRemainder(dividingBy: 1)
        let x: CGFloat = size * CGFloat((column - 0.5) * 1.35)
        let y: CGFloat = size * CGFloat(phase * 1.4 - 0.7)
        return RoundedRectangle(cornerRadius: 1).fill(colors[index % colors.count])
            .frame(width: size * 0.05, height: size * 0.09)
            .rotationEffect(.degrees(time * 200 + Double(index) * 40))
            .offset(x: x, y: y).opacity(1 - phase * 0.6)
    }
}

/// Auswahl im Profil: freigeschaltete Animationen an- und ausschalten.
struct AvatarEffectPickerView: View {
    let uid: String
    let username: String
    let avatarUrl: String?
    @State private var unlocked: [String] = []
    @State private var active = ""
    @State private var message: String?
    private let functions = Functions.functions(region: "europe-west3")

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                ZStack {
                    AuthorAvatar(avatarUrl: avatarUrl, username: username, size: 110)
                    if let effect = AvatarEffect(rawValue: active) { AvatarEffectView(effect: effect, size: 110) }
                }.padding(.vertical, RVSpacing.xl)
                RVGroup {
                    row("", featureText("Keine Animation", "No animation"), locked: false)
                    ForEach(AvatarEffect.allCases) { effect in
                        RVDivider()
                        row(effect.rawValue, effect.title, locked: !unlocked.contains(effect.rawValue))
                    }
                }
                Text(featureText("„2026 → 2027“ bekommt nur, wer zwischen dem 31.12. um 20 Uhr und dem 1.1. um 4 Uhr die App geöffnet hat.",
                                 "“2026 → 2027” is only for people who opened the app between 8 pm on 31 Dec and 4 am on 1 Jan."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
            }.padding(.vertical, RVSpacing.l)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Profil-Animation", "Profile animation")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .toast($message)
    }

    private func row(_ id: String, _ title: String, locked: Bool) -> some View {
        Button { Task { await choose(id) } } label: {
            HStack {
                Text(title).foregroundColor(locked ? AppColor.textSecondary : AppColor.textPrimary)
                Spacer()
                if locked { Image(systemName: "lock.fill").foregroundColor(AppColor.textSecondary) }
                else if active == id { Image(systemName: "checkmark").foregroundColor(AppColor.accent) }
            }.padding(RVSpacing.l).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(locked)
    }

    private func load() async {
        // Die freien Animationen gehen ohne Server; nur 2026/27 schaltet er frei.
        active = AvatarEffectStore.shared.value(uid)
        unlocked = AvatarEffect.allCases.filter { $0 != .newyear2627 }.map(\.rawValue)
        do {
            let data = try await functions.httpsCallable("getAvatarEffects").call().data as? [String: Any] ?? [:]
            unlocked = data["unlocked"] as? [String] ?? unlocked
            active = data["active"] as? String ?? active
            AvatarEffectStore.shared.set(uid, active)
        } catch { message = error.localizedDescription }
    }

    private func choose(_ id: String) async {
        do {
            _ = try await functions.httpsCallable("setAvatarEffect").call(["effect": id])
            active = id
            AvatarEffectStore.shared.set(uid, id)
        } catch { message = error.localizedDescription }
    }
}
