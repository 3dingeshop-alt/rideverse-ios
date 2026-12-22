import SwiftUI

/// Weihnachtliche Töne des Adventskalenders (nur dort verwendet). Spiegel zu Android `RvAdvent*`.
enum AdventColor {
    static let pineDeep = Color(hex: 0x0A2A22)
    static let pine = Color(hex: 0x14503A)
    static let red = Color(hex: 0xB3202A)
    static let redDeep = Color(hex: 0x7E141C)
    static let gold = Color(hex: 0xE8B84A)
    static let snow = Color(hex: 0xF3F6FA)
    /// Violetter Winterhimmel der neuen Optik (Spiegel zu Android `AdvPurple*`).
    static let purpleDeep = Color(hex: 0x241046)
    static let purple = Color(hex: 0x3B2175)
    static let purpleSoft = Color(hex: 0x5A3A9C)
    static let ticketBlue = Color(hex: 0x5CC8F2)
}

/// WhatsApp-Kanal von RideVerse: Hier wird in der Adventswoche über die Verlosung abgestimmt.
let adventWhatsAppURL = URL(string: "https://whatsapp.com/channel/0029VbDt6zm17EmtQdLfk83W")!

/// Adventskalender (V2): 33 Türen vom 22.11. (eine Woche vor dem 1. Advent) bis Heiligabend, weihnachtliche Optik mit Schneefall,
/// Musik in Schleife und einem kurzen Klang beim Öffnen. Jede Tür zeigt einen Gruß mit Winter-Tipp; geöffnete Türen zeigen den
/// Kurztitel. Verpasste Türen lassen sich nachholen. Für ein Los je Tür sieht jedes Konto (auch Plus) eine kurze Werbung.
/// Hinter den Advents-Sonntagen und Heiligabend liegen Preise (Foto und Titel, vom Admin gepflegt). Der Admin schaltet mit langem
/// Druck auf den Titel eine Vorschau (alle Türen offen, nichts wird gespeichert) ein und aus und verwaltet Preise und Ziehung.
/// Spiegel zu Android `AdventScreen`.
struct AdventView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var model = AdventModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var dialogDay: Int?
    @State private var hint: String?
    @State private var showPrizeAdmin = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
    private var prizeDoorSet: Set<Int> { Set(AdventDays.prizeDoors.values) }

    var body: some View {
        ZStack {
            // Oben weihnachtliches Tannengrün, nach unten weich in die App-Farbe übergehend – kein harter Schnitt zur Menüleiste.
            LinearGradient(colors: [AdventColor.purpleDeep, AdventColor.purple, AdventColor.purpleSoft, AdventColor.purpleDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            SnowfallView().ignoresSafeArea().allowsHitTesting(false)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    if let wins = model.state?.wins, !wins.isEmpty {
                        WinClaimSection(wins: wins, clockOffset: model.state?.clockOffset ?? 0) { Task { await model.refresh() } }
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(1...AdventDays.doors, id: \.self) { day in
                            DoorView(day: day, state: model.doorState(day), opened: model.opened.contains(day),
                                     hasTicket: model.state?.tickets.contains(day) == true, hasPrize: prizeDoorSet.contains(day),
                                     isBonus: model.state?.bonusDoors.contains(day) == true) { tap(day) }
                        }
                    }
                    footer
                }
                .padding(.horizontal, 16).padding(.bottom, 120)
            }
            if let hint {
                VStack { Spacer(); Text(hint).font(.subheadline).foregroundColor(AdventColor.snow)
                    .padding(.horizontal, 18).padding(.vertical, 10).background(Color.black.opacity(0.55), in: Capsule()).padding(.bottom, 100) }
                    .transition(.opacity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { model.muted.toggle() } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").foregroundColor(.white.opacity(0.9))
                }
                .accessibilityLabel(model.muted ? featureText("Ton einschalten", "Turn sound on") : featureText("Ton ausschalten", "Turn sound off"))
            }
        }
        .sheet(item: Binding(get: { dialogDay.map { DoorID(day: $0) } }, set: { dialogDay = $0?.day })) { item in
            let state = model.state
            DoorDialog(
                day: item.day, saying: model.sayings[item.day], kind: model.kinds[item.day], quiz: model.quizzes[item.day], isBonus: state?.bonusDoors.contains(item.day) == true,
                hasTicket: state?.tickets.contains(item.day) == true,
                canEarn: state?.eligible == true && state?.tickets.contains(item.day) != true && item.day <= model.openUpTo,
                busy: model.busy, eligibleReason: state?.reason,
                watch: { if let user = auth.currentUser { Task { await model.watchAd(day: item.day, user: user) } } },
                close: { dialogDay = nil }
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showPrizeAdmin, onDismiss: { Task { await model.refresh() } }) { AdventPrizeAdminView() }
        .task {
            if let uid = auth.currentUser?.uid { model.bind(uid: uid) }
            AdventReminders.requestPermissionIfNeeded()
            await model.refresh()
        }
        .onChange(of: model.message) { text in if let text { flash(text); model.message = nil } }
        .onAppear { updateSound() }
        .onDisappear { model.sound.stop() }
        .onChange(of: model.muted) { _ in updateSound() }
        .onChange(of: scenePhase) { _ in updateSound() }
    }

    /// Kopf wie in der Vorlage: Tannen mit Schnee, Titel und Untertitel.
    private var header: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .top) {
                AdventPines().frame(height: 170)
            }
            VStack(spacing: 2) {
                Text(featureText("Adventskalender", "Advent calendar")).font(.system(size: 34, weight: .bold)).foregroundColor(.white)
                Text(featureText("Öffne jeden Tag ein Türchen", "Open a little door every day")).font(.subheadline).foregroundColor(.white.opacity(0.75))
                if model.preview {
                    Text(featureText("Vorschau aktiv", "Preview active")).font(.caption.weight(.semibold)).foregroundColor(AdventColor.purpleDeep)
                        .padding(.horizontal, 10).padding(.vertical, 3).background(AdventColor.gold, in: Capsule()).padding(.top, 6)
                }
            }
            // Nur der Admin: langer Druck auf den Titel schaltet die Vorschau (alle Türen offen, nichts gespeichert).
            .onLongPressGesture(minimumDuration: 0.8) {
                guard auth.currentUser?.role == .admin else { return }
                model.preview.toggle()
                flash(model.preview ? featureText("Vorschau an – nichts wird gespeichert.", "Preview on – nothing is saved.") : featureText("Vorschau aus.", "Preview off."))
            }
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
    }

    /// Karten unter den Türen: Lostopf, Einladung, Preise, Admin-Knopf, WhatsApp.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            PotCard(state: model.state, eligible: model.state?.eligible, reason: model.state?.reason)
            InviteCard()
            if let prizes = model.state?.prizes, !prizes.isEmpty {
                PrizeShelf(prizes: prizes, wonKeys: model.state?.wonKeys ?? [], openUpTo: model.openUpTo)
            }
            if auth.currentUser?.role == .admin {
                Button { showPrizeAdmin = true } label: {
                    Label(featureText("Preise & Ziehung verwalten", "Manage prizes & draw"), systemImage: "gift")
                        .font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.purpleDeep)
                        .frame(maxWidth: .infinity).padding(.vertical, 11).background(AdventColor.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(RVPressStyle(scale: 0.97))
            }
            Button { openURL(adventWhatsAppURL) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 22)).foregroundColor(AdventColor.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("Abstimmung im WhatsApp-Kanal", "Vote in the WhatsApp channel")).font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.snow)
                        Text(featureText("In der Adventswoche stimmst du dort ab, was verlost wird.", "During Advent week you vote there on what gets raffled."))
                            .font(.caption).foregroundColor(AdventColor.snow.opacity(0.75)).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    Text(featureText("Zum Kanal", "Open")).font(.footnote.weight(.semibold)).foregroundColor(AdventColor.gold)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdventColor.gold.opacity(0.45), lineWidth: 1))
            }
            .buttonStyle(RVPressStyle(scale: 0.98))
        }
        .padding(.top, 10)
    }

    private func updateSound() {
        if scenePhase == .active && !model.muted { model.sound.startLoop() } else { model.sound.pauseLoop() }
    }

    private func flash(_ text: String) {
        withAnimation { hint = text }
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); withAnimation { hint = nil } }
    }

    private func tap(_ day: Int) {
        if model.canOpen(day) {
            if model.open(day) && !model.muted { model.sound.playDing() }
            model.loadSaying(day)
            dialogDay = day
        } else {
            let date = AdventDays.doorDate(day).formatted(.dateTime.day().month(.wide))
            flash(featureText("Tür \(day) öffnet am \(date).", "Door \(day) opens on \(date)."))
        }
    }
}

private struct DoorID: Identifiable { let day: Int; var id: Int { day } }

private struct DoorView: View {
    let day: Int
    let state: DoorState
    let opened: Bool
    let hasTicket: Bool
    let hasPrize: Bool
    let isBonus: Bool
    let action: () -> Void
    @State private var pulse = false

    private var locked: Bool { state == .locked }

    var body: some View {
        Button(action: action) {
            ZStack {
                // Milchglas: heller Verlauf mit feinem Rand; gesperrte Türen sind blasser.
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(locked ? 0.12 : 0.22), .white.opacity(locked ? 0.05 : 0.10)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.30), lineWidth: 1)
                SnowDrift(seed: day, locked: locked).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                border
                if opened {
                    VStack(spacing: 2) {
                        if hasTicket {
                            // Los im Topf: Ticket-Symbol und Anzahl wie in der Vorlage („+1 Ticket“).
                            let count = isBonus ? 2 : 1
                            Image(systemName: "ticket.fill").font(.system(size: 26)).foregroundColor(AdventColor.ticketBlue)
                            Text("+\(count)").font(.headline.weight(.bold)).foregroundColor(.white)
                            Text(count == 1 ? featureText("Los", "Ticket") : featureText("Lose", "Tickets")).font(.system(size: 10)).foregroundColor(.white.opacity(0.85))
                        } else {
                            Text("\(day)").font(.system(size: 21, weight: .bold)).foregroundColor(.white)
                            Text(day >= 1 && day <= AdventTexts.shortTitles.count ? featureText(AdventTexts.shortTitles[day - 1].de, AdventTexts.shortTitles[day - 1].en) : "")
                                .font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(0.85))
                                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                        }
                    }
                    .padding(.horizontal, 4)
                } else {
                    Text("\(day)").font(.system(size: 28, weight: .bold)).foregroundColor(.white.opacity(locked ? 0.78 : 1))
                }
                if locked {
                    VStack { HStack { Spacer(); Image(systemName: "lock.fill").font(.system(size: 11)).foregroundColor(.white.opacity(0.7)).padding(8) }; Spacer() }
                }
                // Hinter dieser Tür liegt ein Preis (Advents-Sonntag oder Heiligabend); Bonus-Tür: eine Werbung bringt zwei Lose.
                VStack {
                    HStack(spacing: 3) {
                        if hasPrize { Image(systemName: "gift.fill").font(.system(size: 12)).foregroundColor(AdventColor.gold) }
                        if isBonus { Text("×2").font(.system(size: 11, weight: .bold)).foregroundColor(AdventColor.gold) }
                        Spacer()
                    }
                    .padding(.leading, 8).padding(.top, 7)
                    Spacer()
                }
            }
            .aspectRatio(0.9, contentMode: .fit)
            .animation(.easeInOut(duration: 0.3), value: opened)
        }
        .buttonStyle(RVPressStyle(scale: 0.94))
        .accessibilityLabel(Text(featureText("Tür \(day)", "Door \(day)")))
        .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true } }
    }

    @ViewBuilder private var border: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if hasPrize { shape.stroke(AdventColor.gold.opacity(0.95), lineWidth: 1.5) }
        else if state == .today && !opened { shape.stroke(Color.white.opacity(pulse ? 1 : 0.35), lineWidth: 2) }
        else if state == .earlier && !opened { shape.stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])) }
    }
}

/// Schneewehe am unteren Rand der Tür: zwei weiche Wellen, je Tür etwas anders.
private struct SnowDrift: View {
    let seed: Int
    let locked: Bool

    var body: some View {
        Canvas { context, size in
            func wave(base: CGFloat, amp: CGFloat, phase: CGFloat, alpha: Double) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: base))
                let steps = 24
                for i in 0...steps {
                    let x = size.width * CGFloat(i) / CGFloat(steps)
                    path.addLine(to: CGPoint(x: x, y: base + amp * sin(CGFloat(i) * 0.55 + phase)))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(.white.opacity(alpha)))
            }
            let k = locked ? 0.8 : 1.0
            wave(base: size.height * 0.80, amp: size.height * 0.035, phase: CGFloat(seed) * 1.7, alpha: 0.16 * k)
            wave(base: size.height * 0.86, amp: size.height * 0.030, phase: CGFloat(seed) * 2.3 + 1, alpha: 0.28 * k)
        }
        .allowsHitTesting(false)
    }
}

/// Tannen mit Schnee und ferne Hügel für den Kopf des Kalenders.
private struct AdventPines: View {
    var body: some View {
        Canvas { context, size in
            let tree = Color(hex: 0xE9DFFA)
            let far = Color(hex: 0xC9B8EE)
            func pine(cx: CGFloat, base: CGFloat, height: CGFloat, color: Color) {
                let width = height * 0.52
                for i in 0..<3 {
                    let top = base - height + CGFloat(i) * height * 0.24
                    let bw = width * (0.55 + 0.23 * CGFloat(i))
                    var p = Path()
                    p.move(to: CGPoint(x: cx, y: top))
                    p.addLine(to: CGPoint(x: cx + bw / 2, y: top + height * 0.44))
                    p.addLine(to: CGPoint(x: cx - bw / 2, y: top + height * 0.44))
                    p.closeSubpath()
                    context.fill(p, with: .color(color))
                }
            }
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: size.height))
            hills.addLine(to: CGPoint(x: 0, y: size.height * 0.78))
            hills.addCurve(to: CGPoint(x: size.width * 0.55, y: size.height * 0.70), control1: CGPoint(x: size.width * 0.25, y: size.height * 0.62), control2: CGPoint(x: size.width * 0.4, y: size.height * 0.82))
            hills.addCurve(to: CGPoint(x: size.width, y: size.height * 0.72), control1: CGPoint(x: size.width * 0.72, y: size.height * 0.58), control2: CGPoint(x: size.width * 0.85, y: size.height * 0.8))
            hills.addLine(to: CGPoint(x: size.width, y: size.height))
            hills.closeSubpath()
            context.fill(hills, with: .color(.white.opacity(0.10)))
            let base = size.height * 0.96
            pine(cx: size.width * 0.20, base: base, height: size.height * 0.52, color: far.opacity(0.7))
            pine(cx: size.width * 0.78, base: base, height: size.height * 0.50, color: far.opacity(0.7))
            pine(cx: size.width * 0.07, base: base, height: size.height * 0.80, color: tree)
            pine(cx: size.width * 0.93, base: base, height: size.height * 0.86, color: tree)
            pine(cx: size.width * 0.31, base: base, height: size.height * 0.40, color: far.opacity(0.55))
            pine(cx: size.width * 0.66, base: base, height: size.height * 0.38, color: far.opacity(0.55))
        }
        .allowsHitTesting(false)
    }
}

/// Quizfrage mit Antworten: Antippen zeigt, ob sie stimmt, plus kurze Erklärung. Bringt keine Lose, die Auswahl wird nicht gespeichert.
private struct QuizBlock: View {
    let quiz: AdventQuiz
    @State private var chosen: Int?

    private func border(_ index: Int) -> Color {
        guard let chosen else { return AdventColor.snow.opacity(0.5) }
        if index == quiz.correct { return AdventColor.gold }
        if index == chosen { return AdventColor.red }
        return AdventColor.snow.opacity(0.2)
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(kindLabel("quiz")).font(.caption.weight(.semibold)).foregroundColor(AdventColor.snow.opacity(0.7))
            Text(featureText(quiz.question.de, quiz.question.en)).font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.gold).multilineTextAlignment(.center)
            ForEach(Array(quiz.options.enumerated()), id: \.offset) { index, option in
                Button { if chosen == nil { chosen = index } } label: {
                    Text(featureText(option.de, option.en)).font(.footnote).foregroundColor(AdventColor.snow).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.horizontal, 12).padding(.vertical, 11)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(border(index), lineWidth: chosen != nil && (index == quiz.correct || index == chosen) ? 2 : 1))
                }
                .buttonStyle(.plain).disabled(chosen != nil)
            }
            if let chosen {
                Text(chosen == quiz.correct ? featureText("Richtig!", "Correct!") : featureText("Leider falsch.", "Not quite."))
                    .font(.subheadline.weight(.bold)).foregroundColor(chosen == quiz.correct ? AdventColor.gold : AdventColor.snow)
                Text(featureText(quiz.explain.de, quiz.explain.en)).font(.caption).foregroundColor(AdventColor.snow.opacity(0.85)).multilineTextAlignment(.center)
            }
        }
    }
}

private struct DoorDialog: View {
    let day: Int
    let saying: (de: String, en: String)?
    let kind: String?
    let quiz: AdventQuiz?
    let isBonus: Bool
    let hasTicket: Bool
    let canEarn: Bool
    let busy: Bool
    let eligibleReason: String?
    let watch: () -> Void
    let close: () -> Void

    var body: some View {
        let text = day >= 1 && day <= AdventTexts.all.count ? AdventTexts.all[day - 1] : (de: "", en: "")
        let short = day >= 1 && day <= AdventTexts.shortTitles.count ? AdventTexts.shortTitles[day - 1] : (de: "", en: "")
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "snowflake").font(.system(size: 40)).foregroundColor(AdventColor.gold)
                Text(featureText("Tür \(day)", "Door \(day)")).font(.system(size: 26, weight: .bold)).foregroundColor(AdventColor.gold)
                Text(featureText(short.de, short.en)).font(.title3.weight(.semibold)).foregroundColor(AdventColor.snow).multilineTextAlignment(.center)
                Text(featureText(text.de, text.en)).font(.body).foregroundColor(AdventColor.snow.opacity(0.92)).multilineTextAlignment(.center)
                // KI-Spruch des Tages (einmal je Tür vom Server erzeugt); fehlt er, bleibt es beim festen Tipp.
                if let quiz {
                    QuizBlock(quiz: quiz)
                } else if let saying {
                    Text(kindLabel(kind)).font(.caption.weight(.semibold)).foregroundColor(AdventColor.snow.opacity(0.7))
                    Text(featureText(saying.de, saying.en)).font(.subheadline.weight(.medium)).foregroundColor(AdventColor.gold).multilineTextAlignment(.center)
                }
                if isBonus {
                    Text(featureText("Bonus-Tür: Für diese Werbung bekommst du zwei Lose.", "Bonus door: this ad gives you two tickets."))
                        .font(.caption.weight(.semibold)).foregroundColor(AdventColor.gold).multilineTextAlignment(.center)
                }
                if hasTicket {
                    Label(featureText("Dein Los liegt im Topf", "Your ticket is in the pot"), systemImage: "ticket.fill").font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.snow)
                } else if canEarn {
                    Button(action: watch) {
                        Text(busy ? featureText("Einen Moment …", "One moment …") : featureText("Werbung ansehen – Los für Tür \(day)", "Watch an ad – ticket for door \(day)"))
                            .font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.gold)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AdventColor.gold, lineWidth: 1.5))
                    }
                    .buttonStyle(RVPressStyle(scale: 0.97)).disabled(busy)
                } else if eligibleReason == "GUARDIAN" {
                    Text(featureText("Für ein Los brauchst du die Zustimmung deiner Eltern (SOS-Bereich).", "For a ticket you need your parents' consent (SOS area).")).font(.caption).foregroundColor(AdventColor.snow.opacity(0.75)).multilineTextAlignment(.center)
                } else if eligibleReason == "AGE" {
                    Text(featureText("Lose gibt es ab 14 Jahren.", "Tickets are available from age 14.")).font(.caption).foregroundColor(AdventColor.snow.opacity(0.75)).multilineTextAlignment(.center)
                }
                Button(action: close) {
                    Text(featureText("Danke, schön!", "Thanks, lovely!")).font(.headline).foregroundColor(AdventColor.pineDeep)
                        .frame(maxWidth: .infinity).padding(.vertical, 13).background(AdventColor.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(RVPressStyle(scale: 0.97))
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [AdventColor.pine, AdventColor.pineDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}

/// Art des täglichen Spruchs (Server liefert `tip`, `fact`, `mission`).
private func kindLabel(_ kind: String?) -> String {
    switch kind {
    case "fact": return featureText("Wusstest du schon?", "Did you know?")
    case "mission": return featureText("Mini-Mission für heute", "Mini mission for today")
    case "quiz": return featureText("Quiz des Tages", "Quiz of the day")
    default: return featureText("Wintertipp", "Winter tip")
    }
}

private func adventPrizeLabel(_ key: String) -> String {
    switch key {
    case "advent1": return featureText("1. Advent", "1st Advent")
    case "advent2": return featureText("2. Advent", "2nd Advent")
    case "advent3": return featureText("3. Advent", "3rd Advent")
    case "advent4": return featureText("4. Advent", "4th Advent")
    default: return featureText("Heiligabend", "Christmas Eve")
    }
}

/// Zeile „Nächste Ziehung“ mit Countdown bis zur Tür des nächsten Preises, auf Basis der Serveruhr (nicht der Geräteuhr).
private struct NextDrawLine: View {
    let next: AdventNextDraw
    let clockOffset: TimeInterval

    private func countdown(_ now: Date) -> String {
        guard let opensAt = next.opensAt else { return featureText("Die Ziehung steht an", "The draw is due") }
        let seconds = Int(opensAt.timeIntervalSince(now.addingTimeInterval(clockOffset)))
        if seconds <= 0 { return featureText("Die Ziehung steht an", "The draw is due") }
        let days = seconds / 86_400
        let clock = String(format: "%02d:%02d:%02d", (seconds % 86_400) / 3_600, (seconds % 3_600) / 60, seconds % 60)
        return days > 0 ? featureText("\(days) Tg. \(clock)", "\(days) d \(clock)") : clock
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let title = next.title.isEmpty ? featureText("Preis folgt", "prize to follow") : next.title
            Text(featureText("Nächste Ziehung: ", "Next draw: ") + adventPrizeLabel(next.key) + " – " + title + " · " + countdown(context.date))
                .font(.caption.weight(.semibold)).foregroundColor(AdventColor.gold)
        }
    }
}

/// Lostopf: Lose dieses Kontos, Gesamttopf, nächste Ziehung mit Countdown, Serie – und falls nötig, warum noch keine Teilnahme möglich ist.
private struct PotCard: View {
    let state: AdventState?
    let eligible: Bool?
    let reason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "gift.fill").font(.system(size: 22)).foregroundColor(AdventColor.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(featureText("Dein Lostopf", "Your prize pot")).font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.snow)
                    Text(caption).font(.caption).foregroundColor(AdventColor.snow.opacity(0.75)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Text("\(state?.totalTickets ?? 0)").font(.title2.weight(.semibold)).foregroundColor(AdventColor.gold)
            }
            if let pot = state?.pot {
                Text(featureText("Im Topf: \(pot.tickets) Lose von \(pot.participants) Teilnehmern", "In the pot: \(pot.tickets) tickets from \(pot.participants) players"))
                    .font(.caption).foregroundColor(AdventColor.snow.opacity(0.85))
            }
            if let state, let next = state.nextDraw { NextDrawLine(next: next, clockOffset: state.clockOffset) }
            if let streak = state?.streak, streak.every > 0 {
                let toGo = streak.every - (streak.length % streak.every)
                Text(streak.length == 0
                     ? featureText("Serie: Öffne jede Tür an ihrem Tag – nach \(streak.every) Türen in Folge gibt es ein Zusatz-Los.", "Streak: open every door on its day – after \(streak.every) in a row you get a bonus ticket.")
                     : featureText("Serie: \(streak.length) Türen in Folge – noch \(toGo) bis zum Zusatz-Los.", "Streak: \(streak.length) doors in a row – \(toGo) to go for a bonus ticket."))
                    .font(.caption).foregroundColor(AdventColor.snow.opacity(0.85))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdventColor.gold.opacity(0.45), lineWidth: 1))
    }

    private var caption: String {
        if eligible == false && reason == "GUARDIAN" { return featureText("Für die Teilnahme brauchst du die Zustimmung deiner Eltern (SOS-Bereich).", "Taking part needs your parents' consent (SOS area).") }
        if eligible == false { return featureText("Lose gibt es ab 14 Jahren.", "Tickets are available from age 14.") }
        return featureText("Jede geöffnete Tür bringt automatisch ein Los. Eine kurze Werbung gibt dir ein weiteres.", "Every door you open gives you a ticket automatically. A short ad gives you one more.")
    }
}

/// Einstieg ins Einladen: beide Seiten bekommen 24 Stunden Plus.
private struct InviteCard: View {
    var body: some View {
        NavigationLink { InviteFriendsView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.badge.plus").font(.system(size: 22)).foregroundColor(AdventColor.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(featureText("Freunde einladen", "Invite friends")).font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.snow)
                    Text(featureText("Ihr beide bekommt 24 Stunden Plus.", "You both get 24 hours of Plus.")).font(.caption).foregroundColor(AdventColor.snow.opacity(0.75))
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdventColor.gold.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Preise hinter den Advents-Sonntagen und Heiligabend: Foto, Titel und Tür; „Gewonnen“ bei eigenen Gewinnen.
private struct PrizeShelf: View {
    let prizes: [AdventPrize]
    let wonKeys: [String]
    let openUpTo: Int

    private func label(_ prize: AdventPrize) -> String {
        switch prize.key {
        case "advent1": return featureText("1. Advent", "1st Advent")
        case "advent2": return featureText("2. Advent", "2nd Advent")
        case "advent3": return featureText("3. Advent", "3rd Advent")
        case "advent4": return featureText("4. Advent", "4th Advent")
        default: return featureText("Heiligabend", "Christmas Eve")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(featureText("Das wird verlost", "What's being raffled")).font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.snow)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(prizes) { prize in
                        VStack(alignment: .leading, spacing: 6) {
                            Color.clear.frame(width: 150, height: 100)
                                .overlay {
                                    CachedAsyncImage(url: prize.imageUrl.flatMap(URL.init(string:))) { phase in
                                        if let image = phase.image { image.resizable().scaledToFill() } else { AdventColor.pineDeep.overlay(Image(systemName: "gift.fill").foregroundColor(AdventColor.gold)) }
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .contentShape(Rectangle())
                            Text(label(prize)).font(.caption.weight(.semibold)).foregroundColor(AdventColor.gold)
                            Text(prize.title).font(.footnote).foregroundColor(AdventColor.snow).lineLimit(2).frame(width: 150, alignment: .leading)
                            if wonKeys.contains(prize.key) { Text(featureText("Gewonnen!", "You won!")).font(.caption.weight(.bold)).foregroundColor(AdventColor.pineDeep).padding(.horizontal, 8).padding(.vertical, 2).background(AdventColor.gold, in: Capsule()) }
                        }
                        .padding(8)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdventColor.gold.opacity(0.35), lineWidth: 1))
                        .opacity(prize.door <= openUpTo ? 1 : 0.8)
                    }
                }
            }
        }
    }
}

/// Einführungsfenster zum Adventskalender: einmal je Konto (kontoweit gespeichert, gilt auch auf anderen Geräten), groß, für alle
/// Nutzer der neuen Version. „Schließen“ bestätigt es. Spiegel zu Android `AdventIntro`.
struct AdventIntroView: View {
    let onConfirm: () -> Void
    @Environment(\.openURL) private var openURL

    private func point(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 24)).foregroundColor(AdventColor.gold).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundColor(AdventColor.snow)
                Text(text).font(.subheadline).foregroundColor(AdventColor.snow.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "snowflake").font(.system(size: 56)).foregroundColor(AdventColor.gold)
                Text(featureText("Der Adventskalender ist da!", "The Advent calendar is here!")).font(.system(size: 28, weight: .bold)).foregroundColor(AdventColor.gold).multilineTextAlignment(.center)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        point("door.left.hand.open", featureText("33 Türen bis Weihnachten", "33 doors until Christmas"),
                              featureText("Ab dem 22. November wartet jeden Tag ein Gruß mit einem Tipp für die kalte Jahreszeit auf dich. Verpasste Türen kannst du nachholen.", "From 22 November a greeting with a tip for the cold season waits for you every day. You can catch up on missed doors."))
                        point("ticket", featureText("Jede Tür = ein Los", "Every door = a ticket"),
                              featureText("Für jede Tür, die du öffnest, legen wir automatisch ein Los in den Lostopf. Siehst du dir zusätzlich eine kurze Werbung an, bekommst du ein weiteres Los.", "For every door you open, a ticket goes into the pot automatically. Watch a short ad as well and you get one more ticket."))
                        point("gift", featureText("Verlosung", "Raffle"),
                              featureText("An den vier Advents-Sonntagen und an Heiligabend werden Preise verlost. Wer gewinnt, wird benachrichtigt.", "Prizes are raffled on the four Advent Sundays and on Christmas Eve. Winners are notified."))
                        point("bubble.left.and.bubble.right", featureText("Abstimmung im WhatsApp-Kanal", "Vote in the WhatsApp channel"),
                              featureText("In der Adventswoche stimmst du im WhatsApp-Kanal ab, was verlost wird.", "During Advent week you vote in the WhatsApp channel on what gets raffled."))
                        point("bell", featureText("Erinnerung", "Reminder"),
                              featureText("Gegen 12 und gegen 20 Uhr erinnern wir dich, solange du das Los des Tages noch nicht eingelöst hast.", "Around 12 and 8 pm we remind you as long as you haven't claimed today's ticket."))
                    }
                }
                Button { openURL(adventWhatsAppURL) } label: {
                    Label(featureText("Zum WhatsApp-Kanal", "Open the WhatsApp channel"), systemImage: "arrow.up.right.square").font(.subheadline.weight(.semibold)).foregroundColor(AdventColor.gold)
                }
                Button(action: onConfirm) {
                    Text(featureText("Schließen", "Close")).font(.headline).foregroundColor(AdventColor.pineDeep)
                        .frame(maxWidth: .infinity).padding(.vertical, 15).background(AdventColor.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(RVPressStyle(scale: 0.97))
            }
            .padding(24)
            .frame(maxHeight: .infinity)
            .background(LinearGradient(colors: [AdventColor.pine, AdventColor.pineDeep], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).stroke(AdventColor.gold, lineWidth: 1.5))
            .padding(.horizontal, 16).padding(.vertical, 48)
        }
    }
}

/// Schneefall in drei Ebenen (fern, mittel, nah): ferne Flocken sind klein, blass und langsam, nahe groß, weich und etwas
/// schneller; alle schwingen sanft hin und her. Reine Zeichnung ohne Interaktion.
private struct SnowfallView: View {
    private struct Flake { let x: Double, phase: Double, cycles: Double, swayCycles: Double, sway: Double, radius: Double, alpha: Double, layer: Int }
    private let flakes: [Flake] = (0..<90).map { i in
        var g = SeededGenerator(seed: UInt64(i) &* 7919 &+ 13)
        let layer = i < 40 ? 0 : (i < 70 ? 1 : 2)
        func r() -> Double { Double.random(in: 0...1, using: &g) }
        let radius: Double, alpha: Double, cycles: Double
        switch layer {
        case 0: radius = 1.1 + r() * 0.9; alpha = 0.25 + r() * 0.2; cycles = Double(2 + Int(r() * 1.99))
        case 1: radius = 2 + r() * 1.5; alpha = 0.4 + r() * 0.25; cycles = Double(3 + Int(r() * 1.99))
        default: radius = 3.5 + r() * 3; alpha = 0.5 + r() * 0.3; cycles = Double(4 + Int(r() * 1.99))
        }
        return Flake(x: r(), phase: r(), cycles: cycles, swayCycles: Double(Int((2 + r() * 3) * 6)), sway: 6 + r() * 22, radius: radius, alpha: alpha, layer: layer)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate / 60
                let progress = t - floor(t)
                for f in flakes {
                    let r = f.radius
                    let y = ((progress * f.cycles + f.phase).truncatingRemainder(dividingBy: 1)) * (size.height + 2 * r) - r
                    let x = f.x * size.width + sin((progress * f.swayCycles + f.phase) * .pi * 2) * f.sway * (0.5 + Double(f.layer) * 0.4)
                    if f.layer == 2 {
                        // Nahe Flocken: weicher Kern mit Hof statt harter Kante.
                        let rect = CGRect(x: x - r * 1.9, y: y - r * 1.9, width: r * 3.8, height: r * 3.8)
                        context.fill(Path(ellipseIn: rect), with: .radialGradient(
                            Gradient(colors: [AdventColor.snow.opacity(f.alpha), AdventColor.snow.opacity(f.alpha * 0.35), .clear]),
                            center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 1.9))
                    } else {
                        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(AdventColor.snow.opacity(f.alpha)))
                    }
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
