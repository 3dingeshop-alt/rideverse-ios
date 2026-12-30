import SwiftUI

struct SceneView: View {
    let scene: Scene_
    var body: some View {
        Clock { t in
            Group { switch scene {
            case .intro: intro(t)
            case .vehicles: vehicles(t)
            case .feed: FeedScene(t: t)
            case .profile: ProfileScene(t: t)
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
            AppIconTile(name: "IconPreview-Original", size: 180)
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
    @StateObject private var first = Reel()
    @StateObject private var second = Reel()
    var body: some View {
        let data = ShowData.shared
        let swipe = ease(t, 3.2, 0.45)
        Stage(kicker: "Feed", title: "Zeig deine Runde.", t: t) {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .top) {
                        page(data.videos.first, first, liked: true).frame(width: geo.size.width, height: geo.size.height)
                            .offset(y: data.videos.count > 1 ? -geo.size.height * swipe : 0)
                        if data.videos.count > 1 {
                            page(data.videos[1], second, liked: false).frame(width: geo.size.width, height: geo.size.height)
                                .offset(y: geo.size.height * (1 - swipe))
                        }
                    }
                    .clipped()
                }
                TabStrip(selected: 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .onAppear { first.start(data.videos.first?.file); second.start(data.videos.dropFirst().first?.file) }
    }

    private func page(_ video: LiveVideo?, _ reel: Reel, liked: Bool) -> some View {
        let data = ShowData.shared
        let hit = liked && t > 1.2
        return ZStack(alignment: .bottomLeading) {
            VideoFrame(reel: reel, fallback: video?.thumb, t: t)
            AppColor.scrimGradient().frame(height: 170)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Avatar(name: data.name, size: 34, picture: data.avatar); Text(data.name).font(.headline)
                    if data.verified { VerifiedBadge(size: 16) }
                }
                Text(video?.caption ?? "").font(.subheadline).lineLimit(2)
            }
            .foregroundColor(.white).padding(14).padding(.trailing, 52)
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Image(systemName: "heart.fill").font(.system(size: 32)).foregroundColor(hit ? AppColor.heart : .white)
                        .scaleEffect(hit ? 1 + 0.5 * (1 - ease(t, 1.2, 0.5)) : 1)
                    Text("\(video?.likes ?? 0)").font(.footnote.bold())
                }
                VStack(spacing: 4) { Image(systemName: "bubble.right.fill").font(.system(size: 28)); Text("\(video?.comments ?? 0)").font(.footnote.bold()) }
                Image(systemName: "arrowshape.turn.up.right.fill").font(.system(size: 28))
            }
            .foregroundColor(.white).shadow(radius: 6).frame(maxWidth: .infinity, alignment: .trailing).padding(14)
            if liked {
                Image(systemName: "heart.fill").font(.system(size: 110)).foregroundColor(AppColor.heart)
                    .scaleEffect(0.4 + ease(t, 1.1, 0.5)).opacity(t > 1.1 ? 1 - ease(t, 1.7, 0.5) : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Burst(t: t, at: 1.15, color: AppColor.heart)
            }
        }
        .clipped()
    }
}

struct ProfileScene: View {
    let t: Double
    var body: some View {
        let data = ShowData.shared
        Stage(kicker: "Profil", title: "Deine Seite.", t: t) {
            VStack(spacing: 14) {
                Avatar(name: data.name, size: 110, picture: data.avatar)
                    .overlay(Circle().stroke(AppColor.brandGradient, lineWidth: 5).rotationEffect(.degrees(t * 90)))
                    .scaleEffect(ease(t, 0.3))
                HStack(spacing: 6) { Text(data.name).font(RVType.display); if data.verified { VerifiedBadge(size: 20) } }
                HStack(spacing: 34) {
                    count(data.following, "Folgt"); count(data.followers, "Follower"); count(data.videos.reduce(0) { $0 + $1.likes }, "Likes")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                    ForEach(Array(data.videos.enumerated()), id: \.offset) { i, video in
                        Color.white.opacity(0.08).aspectRatio(0.7, contentMode: .fit)
                            .overlay { if let thumb = video.thumb { Image(uiImage: thumb).resizable().scaledToFill() } }
                            .clipped().scaleEffect(ease(t, 0.9 + Double(i) * 0.12))
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundColor(.white)
        }
    }

    private func count(_ value: Int, _ label: String) -> some View {
        VStack { Text("\(Int(Double(value) * ease(t, 0.6, 1.4)))").font(RVType.number); Text(label).font(.caption).foregroundColor(AppColor.textSecondary) }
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
                    Avatar(name: ShowData.shared.name, size: 46, picture: ShowData.shared.avatar).overlay(Circle().stroke(.white, lineWidth: 3))
                        .position(x: w * 0.2 + CGFloat(sin(t)) * 18, y: h * 0.72 + CGFloat(cos(t * 0.8)) * 14)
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
                    ForEach(["Kontakt 1", "Kontakt 2"], id: \.self) { name in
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
        let cars = ShowData.shared.vehicles
        let index = cars.isEmpty ? 0 : min(cars.count - 1, Int(t / (8 * beat / Double(cars.count))))
        let car = cars.isEmpty ? nil : cars[index]
        let local = t - Double(index) * (8 * beat / Double(max(1, cars.count)))
        Stage(kicker: "Garage", title: "Dein Fahrzeug, gepflegt.", t: t) {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Color.white.opacity(0.06).frame(height: 300)
                        .overlay {
                            if let photo = car?.photo {
                                Image(uiImage: photo).resizable().scaledToFill().scaleEffect(1.25 - 0.2 * ease(local, 0, 1.6))
                            } else {
                                Image(systemName: "scooter").font(.system(size: 130)).foregroundStyle(AppColor.brandGradient)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(car?.title ?? "Deine Maschine").font(RVType.display)
                    if let detail = car?.detail, !detail.isEmpty { Text(detail).foregroundColor(AppColor.textSecondary) }
                }
                .foregroundColor(.white).card().offset(x: 380 * (1 - ease(local, 0, 0.35)))
                ForEach(Array((car?.mods ?? []).enumerated()), id: \.offset) { i, mod in
                    HStack { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundColor(AppColor.success); Text(mod).font(.headline).lineLimit(1); Spacer() }
                        .foregroundColor(.white).card().rise(local, 0.5 + Double(i) * 0.2)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct CalendarScene: View {
    let t: Double
    var body: some View {
        let events = ShowData.shared.events
        Stage(kicker: "Zweitaktkalender", title: "Kein Treffen mehr verpassen.", t: t) {
            VStack(spacing: 14) {
                ForEach(Array(events.enumerated()), id: \.element.id) { i, event in
                    HStack(spacing: 14) {
                        VStack(spacing: 0) { Text(event.day).font(RVType.number); Text(event.month).font(.caption.bold()) }
                            .foregroundColor(AppColor.onBrand).frame(width: 62, height: 62)
                            .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.name).font(.headline).foregroundColor(.white).lineLimit(2)
                            Text(event.place).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let photo = event.photo {
                            Image(uiImage: photo).resizable().scaledToFill().frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .card().offset(x: 420 * (1 - ease(t, 0.35 + Double(i) * 0.3)))
                }
                Spacer(minLength: 0)
                TabStrip(selected: 3)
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
    @StateObject private var reel = Reel()
    var body: some View {
        let data = ShowData.shared
        let video = data.videos.count > 2 ? data.videos[2] : data.videos.last
        let blur = 14 * ease(t, 2.0, 0.8)
        Stage(kicker: "Kamera", title: "Nur dein Moped ist scharf.", t: t) {
            ZStack(alignment: .bottom) {
                VideoFrame(reel: reel, fallback: video?.thumb, t: t).blur(radius: blur)
                VideoFrame(reel: reel, fallback: video?.thumb, t: t)
                    .mask { Ellipse().frame(width: 270, height: 320).blur(radius: 30) }
                    .opacity(t > 2 ? 1 : 0)
                RoundedRectangle(cornerRadius: 14).stroke(AppColor.gold, lineWidth: 3).frame(width: 220, height: 250)
                    .scaleEffect(1.5 - 0.5 * ease(t, 1.4)).opacity(ease(t, 1.4)).frame(maxHeight: .infinity)
                VStack(spacing: 14) {
                    Label("Unschärfe", systemImage: "camera.aperture").font(.headline).foregroundColor(t > 2 ? .black : .white)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(t > 2 ? AppColor.gold : Color.black.opacity(0.5), in: Capsule())
                    Circle().stroke(.white, lineWidth: 5).frame(width: 74, height: 74).overlay(Circle().fill(AppColor.signal).padding(8))
                }
                .padding(.bottom, 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .onAppear { reel.start(video?.file) }
    }
}

struct ClubScene: View {
    let t: Double
    var body: some View {
        let clubs = ShowData.shared.clubs
        Stage(kicker: "Clubs & Funk", title: "Fahrt zusammen.", t: t) {
            VStack(spacing: 12) {
                ForEach(Array(clubs.prefix(4).enumerated()), id: \.element.id) { i, club in
                    HStack(spacing: 14) {
                        Avatar(name: club.name, size: 54, picture: club.logo)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(club.name).font(.headline).lineLimit(1)
                            Text([club.city, club.members == 1 ? "1 Mitglied" : "\(club.members) Mitglieder"].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundColor(AppColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(.white).card().scaleEffect(0.6 + 0.4 * ease(t, 0.3 + Double(i) * 0.2)).opacity(ease(t, 0.3 + Double(i) * 0.2))
                }
                HStack(spacing: 5) {
                    ForEach(0..<24, id: \.self) { i in
                        Capsule().fill(AppColor.brandGradient).frame(width: 7, height: 14 + 70 * abs(sin(t * 7 + Double(i) * 0.9)) * ease(t, 1.6))
                    }
                }
                .frame(height: 90)
                Label("Funk in der Gruppe", systemImage: "waveform").font(.headline).foregroundColor(.white).card().rise(t, 1.8)
                Spacer(minLength: 0)
            }
        }
    }
}

struct ColorScene: View {
    let t: Double
    private static let worlds: [(RVPalette, String)] = [(.neon, "IconPreview-Nacht"), (.racing, "IconPreview-Rot"), (.forest, "IconPreview-Polar"),
        (.lava, "IconPreview-Sunset"), (.gold, "IconPreview-Gold2627"), (.zweitakt, "IconPreview-Zweitakt"), (.aurora, "IconPreview-Original")]
    var body: some View {
        let entry = Self.worlds[min(Self.worlds.count - 1, Int(t / beat))]
        let brand = Color(hex: entry.0.brand)
        VStack(spacing: 30) {
            Text("Deine Farbe.\nDein Symbol.").font(.system(size: 38, weight: .heavy).width(.expanded)).multilineTextAlignment(.center)
            AppIconTile(name: entry.1, size: 240)
                .rotation3DEffect(.degrees(360 * ease(t.truncatingRemainder(dividingBy: beat), 0, 0.3)), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .shadow(color: brand, radius: 40)
            Text(entry.0.title).font(RVType.display).foregroundColor(brand)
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
            AppIconTile(name: "IconPreview-Original", size: 150).scaleEffect(0.7 + 0.3 * ease(t, 0, 0.6))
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

struct AppIconTile: View {
    let name: String
    let size: CGFloat
    var body: some View {
        Image(name).resizable().scaledToFill().frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }
}

/// Die Leiste der App unten: Start, Karte, Plus, Garage, Zweitakt, Profil.
struct TabStrip: View {
    let selected: Int
    var body: some View {
        HStack(spacing: 0) {
            item(0, "Start", Image(systemName: "house"))
            item(1, "Karte", Image(systemName: "map"))
            Image(systemName: "plus").font(.system(size: 17, weight: .bold)).foregroundColor(AppColor.onBrand)
                .frame(width: 44, height: 32).background(AppColor.pulse, in: RoundedRectangle(cornerRadius: 10)).frame(maxWidth: .infinity)
            item(2, "Garage", Image(systemName: "wrench.and.screwdriver"))
            item(3, "Zweitakt", Image("TabCalendar2T").renderingMode(.template))
            item(4, "Profil", Image(systemName: "person.circle"))
        }
        .padding(.vertical, 8).background(Color.black)
    }
    private func item(_ index: Int, _ title: String, _ icon: Image) -> some View {
        VStack(spacing: 3) {
            icon.resizable().scaledToFit().frame(width: 22, height: 22)
            Text(title).font(.caption2)
        }
        .foregroundColor(index == selected ? .white : AppColor.textSecondary).frame(maxWidth: .infinity)
    }
}
