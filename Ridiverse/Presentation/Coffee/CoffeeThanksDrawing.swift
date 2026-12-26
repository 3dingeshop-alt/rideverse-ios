import SwiftUI

/// Ablauf des Dankeschöns in Sekunden: Tasse fällt ins Bild, wird vollgetankt, Bohnen-Feuerwerk, dann fahren die Mopeds vorbei
/// (klein eins, mittel zwei, groß drei).
enum CoffeeThanksTimeline {
    static let landed: Double = 0.85
    static let pourStart: Double = 0.95
    static let burst: Double = 2.55
    static let rideStart: Double = 2.75
    static let rideDuration: Double = 2.7
    static let rideGap: Double = 0.95

    static func total(_ size: CoffeeSize) -> Double {
        rideStart + Double(size.riders - 1) * rideGap + rideDuration + 0.15
    }
}

/// Zeichnet die Szene; Straße, Himmel und Moped kommen aus der Startanimation. Feste Geometrie entsteht einmal je Flächengröße.
final class CoffeeThanksRenderer {
    private struct Bean { let angle: CGFloat; let power: CGFloat; let spin: CGFloat; let scale: CGFloat; let light: Bool }

    private var cachedSize: CGSize = .zero
    private var metrics: SplashMetrics?
    private var backdrop: SplashBackdrop?
    private let moped = SplashMoped()
    private let beans: [Bean]

    init() {
        var random = SplashRandom(seed: 27)
        beans = (0..<90).map { _ in
            Bean(angle: SplashMath.lerp(-162, -18, random.next()), power: SplashMath.lerp(0.55, 1.35, random.next()),
                 spin: SplashMath.lerp(-9, 9, random.next()), scale: SplashMath.lerp(0.7, 1.35, random.next()), light: random.next() > 0.6)
        }
    }

    static func mugCenter(_ size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.385) }

    func draw(_ context: GraphicsContext, size: CGSize, time seconds: Double, coffee: CoffeeSize) {
        guard size.width > 0, size.height > 0 else { return }
        if size != cachedSize || metrics == nil || backdrop == nil {
            let fresh = SplashMetrics(size: size)
            metrics = fresh
            backdrop = SplashBackdrop(metrics: fresh)
            cachedSize = size
        }
        guard let m = metrics, let backdrop else { return }
        let t = CGFloat(seconds)
        let total = CGFloat(CoffeeThanksTimeline.total(coffee))
        let scroll = m.w * 1.6 * SplashMath.easeOutCubic(t / total)
        let center = Self.mugCenter(size)
        let mugScale = m.base * 0.40 / 100

        backdrop.drawSky(context, time: t, p: 1)
        backdrop.drawLandscape(context, scroll: scroll)
        backdrop.drawRoad(context, scroll: scroll, mopedX: center.x)
        drawFireworks(context, m: m, t: t, coffee: coffee)
        drawGlow(context, m: m, t: t, center: center)
        drawRiders(context, m: m, t: t, scroll: scroll, coffee: coffee)
        backdrop.drawForeground(context, scroll: scroll)

        let fill = SplashMath.smoothStep(CGFloat(CoffeeThanksTimeline.pourStart) + 0.2, CGFloat(CoffeeThanksTimeline.burst), t)
        let calm = 1 - SplashMath.smoothStep(CGFloat(CoffeeThanksTimeline.burst), CGFloat(CoffeeThanksTimeline.burst) + 1.4, t)
        let wave = fill > 0 ? max(calm, 0.18) : 0
        drawSteam(context, t: t, center: center, scale: mugScale)

        var mug = context
        let drop = Self.bounce(SplashMath.clamp01((t - 0.15) / CGFloat(CoffeeThanksTimeline.landed - 0.15 + 0.45)))
        mug.translateBy(x: center.x, y: center.y - (1 - drop) * (center.y + 80 * mugScale))
        // Beim Volltanken hüpft die Tasse kurz.
        let hop = Self.pulse(t - CGFloat(CoffeeThanksTimeline.burst), length: 0.45)
        mug.scaleBy(x: mugScale * (1 + 0.12 * hop), y: mugScale * (1 + 0.12 * hop))
        drawStream(mug, t: t, fill: fill, top: -(center.y + 20) / mugScale)
        CoffeeMugDrawing(fill: fill, time: t, wave: wave).draw(in: mug)

        drawBurst(context, m: m, t: t, origin: CGPoint(x: center.x, y: center.y - 44 * mugScale), coffee: coffee)
    }

    // MARK: Bausteine

    /// Fallen mit kleinem Nachfedern (0 → 1).
    private static func bounce(_ x: CGFloat) -> CGFloat {
        if x < 0.5 { return 4 * x * x }
        let y = x - 0.75
        return 1 - max(0, 0.0625 - y * y) * 1.6
    }

    private static func pulse(_ t: CGFloat, length: CGFloat) -> CGFloat {
        guard t > 0, t < length else { return 0 }
        return sin(.pi * t / length)
    }

    private func drawGlow(_ context: GraphicsContext, m: SplashMetrics, t: CGFloat, center: CGPoint) {
        let strength = SplashMath.smoothStep(1.2, 2.7, t)
        guard strength > 0 else { return }
        var light = context
        light.blendMode = .plusLighter
        let radius = m.base * (0.55 + 0.02 * sin(t * 2.2))
        light.splashCircle(center.x, center.y, radius, .radialGradient(
            Gradient(colors: [CoffeePalette.glow.opacity(0.42 * strength), CoffeePalette.glow.opacity(0.10 * strength), .clear]),
            center: center, startRadius: 0, endRadius: radius))
    }

    private func drawStream(_ c: GraphicsContext, t: CGFloat, fill: CGFloat, top: CGFloat) {
        let start = CGFloat(CoffeeThanksTimeline.pourStart)
        let end = CGFloat(CoffeeThanksTimeline.burst)
        guard t > start, t < end + 0.05 else { return }
        let surface = CoffeeMugDrawing.surfaceY(fill)
        let head = SplashMath.lerp(top, surface, SplashMath.easeInCubic((t - start) / 0.28))
        let tail = SplashMath.lerp(top, surface, SplashMath.easeInCubic((t - end + 0.25) / 0.3))
        guard head > tail else { return }
        var path = Path()
        let steps = 24
        for i in 0...steps {
            let y = SplashMath.lerp(tail, head, CGFloat(i) / CGFloat(steps))
            let point = CGPoint(x: sin(y * 0.05 + t * 14) * 1.1, y: y)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        c.stroke(path, with: .color(CoffeePalette.brown), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        c.stroke(path, with: .color(CoffeePalette.crema.opacity(0.75)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
    }

    private func drawSteam(_ context: GraphicsContext, t: CGFloat, center: CGPoint, scale: CGFloat) {
        let strength = SplashMath.smoothStep(2.0, 3.4, t)
        guard strength > 0 else { return }
        var layer = context
        layer.addFilter(.blur(radius: 3.5 * scale))
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: scale, y: scale)
        for k in 0..<3 {
            let base = CGFloat(k - 1) * 20
            var path = Path()
            for i in 0...14 {
                let s = CGFloat(i) / 14
                let point = CGPoint(x: base + sin(s * 6 - t * 2.4 + CGFloat(k) * 1.9) * (3 + 7 * s), y: -52 - s * 46)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            layer.stroke(path, with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.5 * strength), .clear]),
                startPoint: CGPoint(x: 0, y: -50), endPoint: CGPoint(x: 0, y: -98)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
    }

    private func drawRiders(_ context: GraphicsContext, m: SplashMetrics, t: CGFloat, scroll: CGFloat, coffee: CoffeeSize) {
        // Das letzte Moped zuerst, damit das vorderste oben liegt.
        for index in (0..<coffee.riders).reversed() {
            let local = (t - CGFloat(CoffeeThanksTimeline.rideStart + Double(index) * CoffeeThanksTimeline.rideGap)) / CGFloat(CoffeeThanksTimeline.rideDuration)
            guard local > 0, local < 1 else { continue }
            let x = SplashMath.lerp(m.w + 60 * m.u, -180 * m.u, local + 0.10 * sin(2 * .pi * local) / 2)
            let pose = SplashMopedPose(centerX: x, distance: scroll + (m.w + 60 * m.u - x), speed: 0.35 + 0.45 * local,
                                       pitchDegrees: -2.4 * SplashMath.smoothStep(0.45, 0.75, local), time: t + CGFloat(index) * 0.37)
            moped.drawRide(context, metrics: m, pose: pose)
        }
    }

    private func drawBurst(_ context: GraphicsContext, m: SplashMetrics, t: CGFloat, origin: CGPoint, coffee: CoffeeSize) {
        let age = t - CGFloat(CoffeeThanksTimeline.burst)
        guard age > 0, age < 3 else { return }
        var light = context
        light.blendMode = .plusLighter
        for k in 0..<2 {
            let ring = (age - CGFloat(k) * 0.12) / 0.75
            guard ring > 0, ring < 1 else { continue }
            let radius = m.base * 0.85 * SplashMath.easeOutCubic(ring)
            light.splashRing(origin.x, origin.y, radius, .color(CoffeePalette.glow.opacity(0.8 * (1 - ring))), m.base * 0.018 * (1 - ring) + 0.5)
        }
        let fade = 1 - SplashMath.smoothStep(2.2, 3, age)
        for bean in beans.prefix(coffee.riders * 30) {
            let rad = bean.angle * .pi / 180
            let reach = m.base * 1.25 * bean.power
            let travel = 1 - exp(-1.7 * age)
            let x = origin.x + cos(rad) * reach * travel * 0.62
            let y = origin.y + sin(rad) * reach * travel * 0.62 + m.base * 0.42 * age * age
            guard y < m.h + 20 else { continue }
            var c = context
            c.opacity = Double(fade)
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(Double(bean.spin * age + rad)))
            let s = m.base * 0.0036 * bean.scale
            c.scaleBy(x: s, y: s)
            c.fill(Path(ellipseIn: CGRect(x: -6, y: -4.2, width: 12, height: 8.4)), with: .color(bean.light ? CoffeePalette.beanLight : CoffeePalette.bean))
            var crease = Path()
            crease.move(to: CGPoint(x: -5.4, y: 0.4))
            crease.addCurve(to: CGPoint(x: 5.4, y: -0.4), control1: CGPoint(x: -1.6, y: -2.6), control2: CGPoint(x: 1.6, y: 2.6))
            c.stroke(crease, with: .color(CoffeePalette.dark), lineWidth: 1.3)
        }
    }

    /// Feuerwerk am Nachthimmel: mittel zwei, groß fünf Raketen.
    private func drawFireworks(_ context: GraphicsContext, m: SplashMetrics, t: CGFloat, coffee: CoffeeSize) {
        let spots: [(x: CGFloat, y: CGFloat, delay: CGFloat, color: Color)] = [
            (0.17, 0.30, 0.35, AppColor.volt), (0.84, 0.27, 0.85, AppColor.cyan), (0.14, 0.47, 1.6, CoffeePalette.glow),
            (0.86, 0.45, 2.2, AppColor.volt), (0.20, 0.27, 3.0, AppColor.cyan),
        ]
        let count = coffee == .large ? 5 : coffee == .medium ? 2 : 0
        guard count > 0 else { return }
        var light = context
        light.blendMode = .plusLighter
        for spot in spots.prefix(count) {
            let age = (t - CGFloat(CoffeeThanksTimeline.burst) - spot.delay) / 1.5
            guard age > 0, age < 1 else { continue }
            let center = CGPoint(x: m.w * spot.x, y: m.h * spot.y)
            let reach = m.base * 0.19 * SplashMath.easeOutCubic(age * 1.3)
            let alpha = (1 - age) * (1 - age)
            for ray in 0..<20 {
                let angle = CGFloat(ray) / 20 * 2 * .pi
                let far = reach * (ray % 2 == 0 ? 1 : 0.68)
                let sink = m.base * 0.06 * age * age
                light.splashLine(center.x + cos(angle) * far * 0.72, center.y + sin(angle) * far * 0.72 + sink,
                                 center.x + cos(angle) * far, center.y + sin(angle) * far + sink * 1.3, spot.color.opacity(alpha), 1.8)
            }
        }
    }
}

/// Ein Bild der Szene samt Text – ohne Zeitsteuerung, damit der Prüflauf auf dem Mac dieselben Bilder erzeugen kann.
struct CoffeeThanksScene: View {
    let coffee: CoffeeSize
    let time: Double
    let size: CGSize
    let renderer: CoffeeThanksRenderer

    private var headline: String {
        switch coffee {
        case .small: return featureText("Danke!", "Thank you!")
        case .medium: return featureText("Danke dir!", "Thanks a lot!")
        case .large: return featureText("Riesen Dank!", "Huge thanks!")
        }
    }

    private var subline: String {
        switch coffee {
        case .small: return featureText("Dein Kaffee ist angekommen.", "Your coffee has arrived.")
        case .medium: return featureText("Vollgetankt. RideVerse rollt weiter.", "Tank full. RideVerse keeps rolling.")
        case .large: return featureText("Randvoll. Die ganze Truppe fährt für dich.", "Filled to the brim. The whole crew rides for you.")
        }
    }

    var spokenText: String { headline + " " + subline }

    var body: some View {
        let t = time - CoffeeThanksTimeline.burst
        let grow = Self.spring(t)
        let subIn = min(1, max(0, (t - 0.35) / 0.4))
        return ZStack {
            Canvas { context, canvas in renderer.draw(context, size: canvas, time: time, coffee: coffee) }
            VStack(spacing: RVSpacing.s) {
                Text(headline).font(RVType.celebration).foregroundColor(AppColor.onMedia)
                    .scaleEffect(grow)
                    .opacity(t > 0 ? 1 : 0)
                Text(subline).font(.headline).foregroundColor(AppColor.gold)
                    .opacity(subIn)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: max(0, size.width - RVSpacing.xxl * 2))
            .position(x: size.width / 2, y: size.height * 0.165)
        }
        .frame(width: size.width, height: size.height)
    }

    /// Text springt auf und federt kurz nach.
    private static func spring(_ t: Double) -> CGFloat {
        guard t > 0 else { return 0.2 }
        return CGFloat(1 - 0.8 * exp(-7 * t) * cos(13 * t))
    }
}
