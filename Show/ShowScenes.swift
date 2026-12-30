import SwiftUI

struct SceneView: View {
    let scene: Scene_
    var body: some View {
        Clock { t in
            Group { switch scene {
            case .intro: intro(t)
            case .vehicles: vehicles(t)
            case .feed: FeedScene(t: t)
            case .map: MapScene(t: t)
            case .sos: SOSScene(t: t)
            case .garage: GarageScene(t: t)
            case .calendar: CalendarScene(t: t)
            case .assistant: AssistantScene(t: t)
            case .camera: CameraScene(t: t)
            case .clubs: ClubScene(t: t)
            case .colors: ColorScene(t: t)
            case .end: EndScene(t: t)
            } }
            .modifier(Entrance(style: scene.rawValue, t: t, length: scene.seconds))
        }
        .ignoresSafeArea()
    }

    private func intro(_ t: Double) -> some View {
        VStack(spacing: 18) {
            Image("SplashMark").resizable().scaledToFit().frame(width: 190)
                .rotation3DEffect(.degrees(360 * ease(t, 0, 0.9)), axis: (x: 0, y: 1, z: 0))
                .scaleEffect(0.2 + 0.8 * ease(t, 0, 0.7)).opacity(ease(t, 0))
                .shadow(color: AppColor.glow, radius: 30 + 20 * sin(t * 6))
            SlamTitle(text: "RideVerse", t: t, size: 46, delay: 0.5).fixedSize()
            Text("Für alles, was zwei Räder hat.").font(.title3.weight(.semibold)).foregroundColor(AppColor.textSecondary).rise(t, 1.0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ZStack { Color.black; SpeedLines(t: t, color: AppColor.pulse); Burst(t: t, at: 0.5) } }
    }

    private func vehicles(_ t: Double) -> some View {
        let items = [("Simson", "fuelpump.fill"), ("Moped", "scooter"), ("E-Scooter", "bolt.fill"), ("E-Bike", "battery.100percent.bolt"), ("Bike", "bicycle")]
        let i = min(items.count - 1, Int(t / beat))
        return ZStack {
            (i % 2 == 0 ? AppColor.pulse : Color.black)
            SpeedLines(t: t * 2.5, color: .white)
            VStack(spacing: 20) {
                Image(systemName: items[i].1).font(.system(size: 120, weight: .bold))
                Text(items[i].0).font(.system(size: 52, weight: .heavy).width(.expanded)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .foregroundColor(i % 2 == 0 ? AppColor.onBrand : .white).padding(20)
            .scaleEffect(2.2 - 1.2 * ease(t, Double(i) * beat, 0.22))
            .rotationEffect(.degrees(Double(i % 2 == 0 ? -12 : 12) * (1 - ease(t, Double(i) * beat, 0.3))))
        }
    }
}

struct FeedScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Feed", title: "Zeig deine Runde.", t: t) {
            ZStack(alignment: .bottomLeading) {
                RideArt(t: t)
                AppColor.scrimGradient().frame(height: 190)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { Avatar(name: "Mila", size: 34); Text("Mila").font(.headline); VerifiedBadge(size: 16) }
                    Text("Feierabendrunde 🌇 #Moped").font(.subheadline)
                }
                .foregroundColor(.white).padding(16)
                VStack(spacing: 18) {
                    VStack(spacing: 4) {
                        Image(systemName: "heart.fill").font(.system(size: 34)).foregroundColor(t > 1.2 ? AppColor.heart : .white)
                            .scaleEffect(t > 1.2 ? 1 + 0.5 * (1 - ease(t, 1.2, 0.5)) : 1)
                        Text("\(128 + Int(ease(t, 1.2, 3) * 214))").font(.footnote.bold())
                    }
                    VStack(spacing: 4) { Image(systemName: "bubble.right.fill").font(.system(size: 30)); Text("24").font(.footnote.bold()) }
                    Image(systemName: "arrowshape.turn.up.right.fill").font(.system(size: 30))
                }
                .foregroundColor(.white).frame(maxWidth: .infinity, alignment: .trailing).padding(16)
                Image(systemName: "heart.fill").font(.system(size: 120)).foregroundColor(AppColor.heart)
                    .scaleEffect(0.4 + ease(t, 1.1, 0.5)).opacity(t > 1.1 ? 1 - ease(t, 1.7, 0.5) : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Burst(t: t, at: 1.15, color: AppColor.heart)
                Text("„Sauberer Sound!“ – Jonas").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    .padding(10).background(Color.black.opacity(0.55), in: Capsule()).rise(t, 2.6)
                    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

struct MapScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Karte", title: "Sieh, was vor dir liegt.", t: t) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Canvas { g, size in
                        for i in 0..<9 {
                            var p = Path(); let y = size.height * CGFloat(i) / 8
                            p.move(to: CGPoint(x: 0, y: y)); p.addCurve(to: CGPoint(x: size.width, y: y + CGFloat((i * 53) % 90) - 45), control1: CGPoint(x: size.width * 0.3, y: y + 60), control2: CGPoint(x: size.width * 0.7, y: y - 60))
                            g.stroke(p, with: .color(.white.opacity(0.10)), lineWidth: i % 3 == 0 ? 9 : 4)
                            var q = Path(); let x = size.width * CGFloat(i) / 8
                            q.move(to: CGPoint(x: x, y: 0)); q.addLine(to: CGPoint(x: x + CGFloat((i * 37) % 70) - 35, y: size.height))
                            g.stroke(q, with: .color(.white.opacity(0.07)), lineWidth: 4)
                        }
                    }
                    Path { p in p.move(to: CGPoint(x: w * 0.15, y: h * 0.85)); p.addCurve(to: CGPoint(x: w * 0.8, y: h * 0.2), control1: CGPoint(x: w * 0.7, y: h * 0.8), control2: CGPoint(x: w * 0.2, y: h * 0.35)) }
                        .trim(from: 0, to: ease(t, 0.4, 3.5)).stroke(AppColor.brandGradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    pin("Rollsplitt", "exclamationmark.triangle.fill", AppColor.warning, 1.0).position(x: w * 0.64, y: h * 0.62)
                    pin("Baustelle", "cone.fill", AppColor.orange, 1.7).position(x: w * 0.3, y: h * 0.4)
                    pin("Tankstelle", "fuelpump.fill", AppColor.success, 2.4).position(x: w * 0.7, y: h * 0.12)
                    ForEach(0..<3, id: \.self) { i in
                        Avatar(name: ["Jonas", "Mila", "Ben"][i], size: 38).overlay(Circle().stroke(.white, lineWidth: 2))
                            .position(x: w * [0.2, 0.75, 0.45][i] + CGFloat(sin(t + Double(i) * 2)) * 18, y: h * [0.66, 0.44, 0.18][i] + CGFloat(cos(t * 0.8 + Double(i))) * 14)
                    }
                    Text("Melden ist für alle kostenlos").font(.headline).foregroundColor(.white).card().rise(t, 3.0)
                        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
                }
            }
            .background(AppColor.surface).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
    private func pin(_ text: String, _ icon: String, _ color: Color, _ at: Double) -> some View {
        Label(text, systemImage: icon).font(.subheadline.bold()).foregroundColor(.black)
            .padding(.horizontal, 12).padding(.vertical, 8).background(color, in: Capsule())
            .scaleEffect(ease(t, at, 0.35)).opacity(ease(t, at, 0.2))
    }
}

struct SOSScene: View {
    let t: Double
    var body: some View {
        let left = max(0, 30 - Int(ease(t, 1.0, 3.2) * 30))
        Stage(kicker: "Sturzerkennung & SOS", title: left > 0 ? "Sturz erkannt?" : "Deine Leute wissen Bescheid.", t: t) {
            VStack(spacing: 26) {
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        let p = (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                        Circle().stroke(AppColor.signal.opacity(1 - p), lineWidth: 3).frame(width: 200 + 130 * p, height: 200 + 130 * p)
                    }
                    Circle().fill(AppColor.signalGradient).frame(width: 220, height: 220)
                    if left > 0 {
                        Text("\(left)").font(.system(size: 92, weight: .heavy).width(.expanded)).monospacedDigit()
                    } else {
                        Image(systemName: "checkmark").font(.system(size: 100, weight: .heavy))
                    }
                }
                .foregroundColor(.white).frame(height: 330)
                .overlay(Burst(t: t, at: 4.2, color: AppColor.signal))
                Text(left > 0 ? "30 Sekunden zum Abbrechen" : "Standort an deine Notfallkontakte").font(.headline).foregroundColor(.white)
                HStack(spacing: 14) {
                    ForEach(["Mama", "Jonas"], id: \.self) { name in
                        HStack { Avatar(name: name, size: 34); Text(name).bold(); Image(systemName: "bell.badge.fill").foregroundColor(AppColor.signal) }
                            .foregroundColor(.white).card()
                    }
                }
                .rise(t, 4.0)
            }
        }
    }
}

struct GarageScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Garage", title: "Dein Fahrzeug, gepflegt.", t: t) {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "scooter").font(.system(size: 110)).foregroundStyle(AppColor.brandGradient).frame(maxWidth: .infinity)
                    Text("Meine S51").font(RVType.display)
                    HStack {
                        Text("\(Int(ease(t, 0.5, 2.5) * 86)) km in 7 Tagen").font(RVType.number)
                        Spacer(); Text("von 120 km").foregroundColor(AppColor.textSecondary)
                    }
                    GeometryReader { bar in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.12))
                            Capsule().fill(AppColor.brandGradient).frame(width: bar.size.width * 0.72 * ease(t, 0.5, 2.5))
                        }
                    }
                    .frame(height: 8)
                }
                .foregroundColor(.white).card().rise(t, 0.3)
                ForEach(Array(["Kette geschmiert", "Reifendruck geprüft", "Zündkerze angesehen"].enumerated()), id: \.offset) { i, task in
                    let done = t > 1.6 + Double(i) * 0.6
                    HStack {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundColor(done ? AppColor.success : AppColor.textSecondary)
                        Text(task).font(.headline); Spacer()
                    }
                    .foregroundColor(.white).card().rise(t, 0.7 + Double(i) * 0.15)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct CalendarScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Zweitaktkalender", title: "Kein Treffen mehr verpassen.", t: t) {
            VStack(spacing: 14) {
                ForEach(Array([("12", "APR", "Ansaugen im Frühling"), ("31", "MAI", "Simson-Treffen am See"), ("19", "JUL", "Nachtausfahrt"), ("06", "SEP", "Abknattern")].enumerated()), id: \.offset) { i, e in
                    HStack(spacing: 16) {
                        VStack(spacing: 0) { Text(e.0).font(RVType.number); Text(e.1).font(.caption.bold()) }
                            .foregroundColor(AppColor.onBrand).frame(width: 62, height: 62)
                            .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: 16))
                        Text(e.2).font(.headline).foregroundColor(.white); Spacer()
                        Image(systemName: i == 1 && t > 2.2 ? "bell.fill" : "bell").foregroundColor(AppColor.accent)
                            .rotationEffect(.degrees(i == 1 && t > 2.2 ? sin(t * 26) * 18 * (1 - ease(t, 2.2, 1.0)) : 0))
                    }
                    .card().offset(x: 420 * (1 - ease(t, 0.35 + Double(i) * 0.22)))
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct AssistantScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "KI-Assistent", title: "Frag einfach.", t: t) {
            VStack(spacing: 14) {
                Text(typed("Mein Moped springt kalt nicht an. Woran liegt das?", t, from: 0.4, perSecond: 42))
                    .font(.body.weight(.semibold)).foregroundColor(AppColor.onBrand).padding(14)
                    .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, alignment: .trailing).opacity(t > 0.4 ? 1 : 0)
                Text(typed("Prüf zuerst drei Dinge:\n\n1. Kommt Sprit an? Benzinhahn und Filter.\n2. Ist die Zündkerze nass oder verrußt?\n3. Gibt es einen Funken?\n\nSchick mir ein Foto der Kerze, dann sehen wir weiter.", t, from: 1.9, perSecond: 60))
                    .font(.body).foregroundColor(.white).frame(maxWidth: .infinity, alignment: .leading).card()
                    .opacity(t > 1.9 ? 1 : 0)
                Spacer(minLength: 0)
            }
        }
    }
}

struct CameraScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Kamera", title: "Nur dein Moped ist scharf.", t: t) {
            ZStack(alignment: .bottom) {
                RideArt(t: t, blur: 16 * ease(t, 1.5, 0.8))
                RoundedRectangle(cornerRadius: 14).stroke(AppColor.gold, lineWidth: 3).frame(width: 180, height: 160)
                    .scaleEffect(1.5 - 0.5 * ease(t, 1.0)).opacity(ease(t, 1.0))
                    .frame(maxHeight: .infinity).offset(y: 90)
                VStack(spacing: 14) {
                    Label("Unschärfe", systemImage: "camera.aperture").font(.headline).foregroundColor(t > 1.5 ? .black : .white)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(t > 1.5 ? AppColor.gold : Color.black.opacity(0.5), in: Capsule())
                    Circle().stroke(.white, lineWidth: 5).frame(width: 74, height: 74).overlay(Circle().fill(AppColor.signal).padding(8))
                }
                .padding(.bottom, 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

struct ClubScene: View {
    let t: Double
    var body: some View {
        Stage(kicker: "Clubs & Funk", title: "Fahrt zusammen.", t: t) {
            VStack(spacing: 16) {
                HStack(spacing: -14) {
                    ForEach(Array(["Mila", "Jonas", "Ben", "Lea", "Tom"].enumerated()), id: \.offset) { i, n in
                        Avatar(name: n, size: 68).overlay(Circle().stroke(.black, lineWidth: 4)).scaleEffect(ease(t, 0.3 + Double(i) * 0.14))
                    }
                }
                Text("Feierabend-Crew").font(RVType.display).foregroundColor(.white).rise(t, 0.8)
                HStack(spacing: 5) {
                    ForEach(0..<24, id: \.self) { i in
                        Capsule().fill(AppColor.brandGradient).frame(width: 7, height: 14 + 86 * abs(sin(t * 7 + Double(i) * 0.9)) * ease(t, 1.2))
                    }
                }
                .frame(height: 110)
                Label("Jonas funkt …", systemImage: "waveform").font(.headline).foregroundColor(.white).card().rise(t, 1.4)
                Text("„Treffpunkt in zehn Minuten.“").font(.title3.weight(.semibold)).foregroundColor(AppColor.textSecondary).rise(t, 2.0)
                Spacer(minLength: 0)
            }
        }
    }
}

struct ColorScene: View {
    let t: Double
    private static let worlds: [RVPalette] = [.neon, .racing, .forest, .lava, .gold, .zweitakt]
    var body: some View {
        let world = Self.worlds[min(Self.worlds.count - 1, Int(t / beat))]
        let brand = Color(hex: world.brand)
        VStack(spacing: 24) {
            Text("Deine Farbe.").font(.system(size: 44, weight: .heavy).width(.expanded))
            RoundedRectangle(cornerRadius: 36, style: .continuous).fill(brand).frame(width: 220, height: 220)
                .overlay(Image(systemName: "scooter").font(.system(size: 110)).foregroundColor(Color(hex: world.onBrand)))
                .rotation3DEffect(.degrees(t / beat * 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            Text(world.title).font(RVType.display).foregroundColor(brand)
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ZStack { RadialGradient(colors: [brand.opacity(0.45), .black], center: .center, startRadius: 20, endRadius: 520); SpeedLines(t: t * 2, color: brand) } }
    }
}

/// Fester Abspann: Zeichen, Name, beide Stores, Folgen und Liken.
struct EndScene: View {
    let t: Double
    var body: some View {
        VStack(spacing: 20) {
            Image("SplashMark").resizable().scaledToFit().frame(width: 170).scaleEffect(0.7 + 0.3 * ease(t, 0, 0.6))
            SlamTitle(text: "RideVerse", t: t, size: 46, delay: 0.3).fixedSize()
            Text("Kostenlos für iPhone und Android").font(.headline).foregroundColor(AppColor.textSecondary).rise(t, 0.6)
            HStack(spacing: 12) {
                Label("App Store", systemImage: "apple.logo").card()
                Label("Google Play", systemImage: "play.fill").card()
            }
            .font(.headline).rise(t, 0.9)
            HStack(spacing: 22) {
                Label("Folgen", systemImage: "plus.circle.fill"); Label("Liken", systemImage: "heart.fill")
            }
            .font(.title3.bold()).foregroundColor(AppColor.accent).scaleEffect(1 + 0.05 * sin(t * 4)).rise(t, 1.4)
        }
        .foregroundColor(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ZStack { Color.black; SpeedLines(t: t, color: AppColor.pulse); Burst(t: t, at: 0.4) } }
    }
}
