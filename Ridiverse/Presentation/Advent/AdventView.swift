import SwiftUI

/// Weihnachtliche Töne des Adventskalenders (nur dort verwendet). Spiegel zu Android `RvAdvent*`.
private enum AdventColor {
    static let pineDeep = Color(hex: 0x0A2A22)
    static let pine = Color(hex: 0x14503A)
    static let red = Color(hex: 0xB3202A)
    static let redDeep = Color(hex: 0x7E141C)
    static let gold = Color(hex: 0xE8B84A)
    static let snow = Color(hex: 0xF3F6FA)
}

/// Adventskalender (V2): 24 Türen vom 1. bis 24. Dezember, weihnachtliche Optik mit Schneefall, Musik in Schleife und
/// einem kurzen Klang beim Öffnen. Jede Tür zeigt einen Gruß mit Winter-Tipp; verpasste Türen lassen sich nachholen.
/// Zugang vorerst nur für den Admin (Vorschau); Lose, Werbung und Verlosung sind noch nicht gebaut. Spiegel zu Android `AdventScreen`.
struct AdventView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var model = AdventModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var dialogDay: Int?
    @State private var hint: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        ZStack {
            LinearGradient(colors: [AdventColor.pineDeep, AdventColor.pine, AdventColor.pineDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            SnowfallView().ignoresSafeArea().allowsHitTesting(false)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(1...AdventDays.doors, id: \.self) { day in
                            let state = AdventDays.state(day)
                            DoorView(day: day, state: model.preview && state == .locked ? .earlier : state, opened: model.opened.contains(day)) { tap(day) }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 96)
            }
            if let hint {
                VStack { Spacer(); Text(hint).font(.subheadline).foregroundColor(AdventColor.snow)
                    .padding(.horizontal, 18).padding(.vertical, 10).background(Color.black.opacity(0.55), in: Capsule()).padding(.bottom, 28) }
                    .transition(.opacity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { model.muted.toggle() } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").foregroundColor(AdventColor.gold)
                }
                .accessibilityLabel(model.muted ? featureText("Ton einschalten", "Turn sound on") : featureText("Ton ausschalten", "Turn sound off"))
            }
        }
        .sheet(item: Binding(get: { dialogDay.map { DoorID(day: $0) } }, set: { dialogDay = $0?.day })) { item in
            DoorDialog(day: item.day) { dialogDay = nil }
                .presentationDetents([.medium])
        }
        .task { if let uid = auth.currentUser?.uid { model.bind(uid: uid) } }
        .onAppear { updateSound() }
        .onDisappear { model.sound.stop() }
        .onChange(of: model.muted) { _ in updateSound() }
        .onChange(of: scenePhase) { _ in updateSound() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "snowflake").font(.system(size: 28)).foregroundColor(AdventColor.gold)
                Text(featureText("Adventskalender", "Advent calendar")).font(.system(size: 32, weight: .bold)).foregroundColor(AdventColor.snow)
            }
            Text(featureText("24 Türen bis Weihnachten – jeden Tag ein Gruß und ein Tipp für die kalte Jahreszeit.", "24 doors until Christmas – a greeting and a winter tip every day."))
                .font(.subheadline).foregroundColor(AdventColor.snow.opacity(0.8))
            if auth.currentUser?.role == .admin {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("Vorschau – nur dein Konto sieht den Kalender", "Preview – only your account sees the calendar")).font(.footnote.weight(.semibold)).foregroundColor(AdventColor.snow)
                        Text(featureText("Alle Türen öffnen, ohne etwas zu speichern", "Open all doors without saving anything")).font(.caption).foregroundColor(AdventColor.snow.opacity(0.7))
                    }
                    Spacer()
                    Toggle("", isOn: $model.preview).labelsHidden().tint(AdventColor.gold)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 6)
            }
        }
        .padding(.top, 4).padding(.bottom, 6)
    }

    private func updateSound() {
        if scenePhase == .active && !model.muted { model.sound.startLoop() } else { model.sound.pauseLoop() }
    }

    private func tap(_ day: Int) {
        if model.canOpen(day) {
            if model.open(day) && !model.muted { model.sound.playDing() }
            dialogDay = day
        } else {
            let date = AdventDays.doorDate(day).formatted(.dateTime.day().month(.wide))
            withAnimation { hint = featureText("Tür \(day) öffnet am \(date).", "Door \(day) opens on \(date).") }
            Task { try? await Task.sleep(nanoseconds: 2_600_000_000); withAnimation { hint = nil } }
        }
    }
}

private struct DoorID: Identifiable { let day: Int; var id: Int { day } }

private struct DoorView: View {
    let day: Int
    let state: DoorState
    let opened: Bool
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(opened ? LinearGradient(colors: [AdventColor.pine, AdventColor.pineDeep], startPoint: .top, endPoint: .bottom)
                                 : LinearGradient(colors: [AdventColor.red, AdventColor.redDeep], startPoint: .top, endPoint: .bottom))
                border
                if opened {
                    VStack(spacing: 2) {
                        Image(systemName: "star.fill").font(.system(size: 22)).foregroundColor(AdventColor.gold)
                        Text("\(day)").font(.footnote.weight(.semibold)).foregroundColor(AdventColor.snow.opacity(0.85))
                    }
                } else {
                    VStack(spacing: 4) {
                        Text("\(day)").font(.system(size: 21, weight: .semibold)).foregroundColor(state == .locked ? AdventColor.gold.opacity(0.6) : AdventColor.gold)
                        if state == .locked { Image(systemName: "lock.fill").font(.system(size: 12)).foregroundColor(AdventColor.gold.opacity(0.5)) }
                    }
                }
            }
            .aspectRatio(0.85, contentMode: .fit)
            .animation(.easeInOut(duration: 0.3), value: opened)
        }
        .buttonStyle(RVPressStyle(scale: 0.94))
        .accessibilityLabel(Text(featureText("Tür \(day)", "Door \(day)")))
        .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true } }
    }

    @ViewBuilder private var border: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if opened { shape.stroke(AdventColor.gold.opacity(0.6), lineWidth: 1) }
        else if state == .today { shape.stroke(AdventColor.gold.opacity(pulse ? 1 : 0.35), lineWidth: 2) }
        else if state == .earlier { shape.stroke(AdventColor.gold.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])) }
    }
}

private struct DoorDialog: View {
    let day: Int
    let close: () -> Void

    var body: some View {
        let text = day >= 1 && day <= AdventTexts.all.count ? AdventTexts.all[day - 1] : (de: "", en: "")
        VStack(spacing: 14) {
            Image(systemName: "star.fill").font(.system(size: 40)).foregroundColor(AdventColor.gold)
            Text(featureText("Tür \(day)", "Door \(day)")).font(.system(size: 26, weight: .bold)).foregroundColor(AdventColor.gold)
            Text(featureText(text.de, text.en)).font(.body).foregroundColor(AdventColor.snow).multilineTextAlignment(.center)
            Button(action: close) {
                Text(featureText("Danke, schön!", "Thanks, lovely!")).font(.headline).foregroundColor(AdventColor.pineDeep)
                    .frame(maxWidth: .infinity).padding(.vertical, 13).background(AdventColor.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(RVPressStyle(scale: 0.97))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [AdventColor.pine, AdventColor.pineDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

/// Sanfter Schneefall hinter dem Kalender (reine Zeichnung, keine Interaktion).
private struct SnowfallView: View {
    private struct Flake { let x: Double, phase: Double, speed: Double, radius: Double, alpha: Double }
    private let flakes: [Flake] = (0..<48).map { i in
        var g = SeededGenerator(seed: UInt64(i) &* 7919 &+ 13)
        return Flake(x: Double.random(in: 0...1, using: &g), phase: Double.random(in: 0...1, using: &g), speed: 0.6 + Double.random(in: 0...0.9, using: &g),
                     radius: 1.5 + Double.random(in: 0...3, using: &g), alpha: 0.25 + Double.random(in: 0...0.5, using: &g))
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate / 16
                let progress = t - floor(t)
                for f in flakes {
                    let y = ((progress * f.speed + f.phase).truncatingRemainder(dividingBy: 1)) * size.height
                    let x = f.x * size.width + sin((progress * f.speed + f.phase) * .pi * 4) * 14
                    context.fill(Path(ellipseIn: CGRect(x: x - f.radius, y: y - f.radius, width: f.radius * 2, height: f.radius * 2)), with: .color(AdventColor.snow.opacity(f.alpha)))
                }
            }
        }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}
