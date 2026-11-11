import SwiftUI

/// Kulisse der Start-Szene in Ebenen mit Parallaxe: Himmel (Sterne, Mond) · ferne Berge · Hügel mit
/// Dorf · Straße mit Laternen und Leitpfosten · Gras im Vordergrund. Alle Pfade sind periodisch und
/// werden gekachelt, damit die Kamerafahrt beliebig lang sein kann. Gegenstück zu `SplashBackdrop.kt`.
final class SplashBackdrop {
    private struct Star {
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let phase: CGFloat
        let rate: CGFloat
        let alpha: CGFloat
    }

    private let m: SplashMetrics
    private let w: CGFloat
    private let h: CGFloat
    private let u: CGFloat
    private let base: CGFloat
    private let horizonY: CGFloat
    private let farPeriod: CGFloat
    private let grassPeriod: CGFloat

    private let moonCenter: CGPoint
    private let moonRadius: CGFloat
    private let lampHeight: CGFloat
    private let lampArm: CGFloat
    private let lampCone: Path

    private let stars: [Star]
    private let mountains: Path
    private let mountainRidge: Path
    private let hills: Path
    private let windows: [CGRect]
    private let grass: Path

    init(metrics: SplashMetrics) {
        m = metrics
        let w = metrics.w
        let h = metrics.h
        let u = metrics.u
        let base = metrics.base
        let horizonY = metrics.roadFarY
        let farPeriod = w * 2
        self.w = w
        self.h = h
        self.u = u
        self.base = base
        self.horizonY = horizonY
        self.farPeriod = farPeriod
        grassPeriod = w

        moonCenter = CGPoint(x: w * 0.79, y: h * 0.145)
        moonRadius = base * 0.050
        let lampHeight = 80 * u
        self.lampHeight = lampHeight
        lampArm = 8 * u

        var cone = Path()
        cone.move(to: CGPoint(x: -1.5 * u, y: 0))
        cone.addLine(to: CGPoint(x: 1.5 * u, y: 0))
        cone.addLine(to: CGPoint(x: 30 * u, y: lampHeight + 9 * u))
        cone.addLine(to: CGPoint(x: -30 * u, y: lampHeight + 9 * u))
        cone.closeSubpath()
        lampCone = cone

        // Sterne.
        var starRandom = SplashRandom(seed: 42)
        var starList: [Star] = []
        starList.reserveCapacity(110)
        for _ in 0..<110 {
            let fy = starRandom.next()
            let x = starRandom.next() * w
            let size = (0.45 + starRandom.next() * starRandom.next() * 0.85) * u * 0.30
            let phase = starRandom.next() * 2 * .pi
            let rate = 1.2 + starRandom.next() * 2.6
            let alpha = (0.35 + 0.65 * starRandom.next()) * (1 - fy * fy * 0.85)
            starList.append(Star(x: x, y: fy * horizonY * 0.86, radius: size, phase: phase, rate: rate, alpha: alpha))
        }
        stars = starList

        // Dreieckswelle (-1..1) – ergibt kantige Gipfel statt weicher Sinushügel.
        func triangleWave(_ theta: CGFloat) -> CGFloat { (2 / .pi) * asin(sin(theta)) }
        func mountainY(_ x: CGFloat) -> CGFloat {
            let t = 2 * .pi * x / farPeriod
            let coarse: CGFloat = 0.50 * triangleWave(2 * t + 0.6)
            let medium: CGFloat = 0.30 * triangleWave(5 * t + 2.1)
            let fine: CGFloat = 0.14 * triangleWave(11 * t + 0.9)
            let grain: CGFloat = 0.06 * sin(23 * t)
            let v = coarse + medium + fine + grain
            return horizonY - base * (0.060 + 0.200 * (0.5 + 0.5 * v))
        }
        func hillY(_ x: CGFloat) -> CGFloat {
            let t = 2 * .pi * x / farPeriod
            let slow = 0.030 * (0.5 + 0.5 * sin(2 * t + 1.0))
            let fast = 0.012 * (0.5 + 0.5 * sin(5 * t + 0.3))
            return horizonY - base * (0.016 + slow + fast)
        }

        // Ferne Berge samt Kammlinie.
        var mountainPath = Path()
        var ridgePath = Path()
        let mountainSteps = 160
        mountainPath.move(to: CGPoint(x: 0, y: horizonY + u))
        for i in 0...mountainSteps {
            let x = farPeriod * CGFloat(i) / CGFloat(mountainSteps)
            let point = CGPoint(x: x, y: mountainY(x))
            mountainPath.addLine(to: point)
            if i == 0 { ridgePath.move(to: point) } else { ridgePath.addLine(to: point) }
        }
        mountainPath.addLine(to: CGPoint(x: farPeriod, y: horizonY + u))
        mountainPath.closeSubpath()
        mountains = mountainPath
        mountainRidge = ridgePath

        // Hügel mit Tannen und Dorf.
        var hillPath = Path()
        var windowList: [CGRect] = []
        let hillSteps = 120
        hillPath.move(to: CGPoint(x: 0, y: horizonY + u))
        for i in 0...hillSteps {
            let x = farPeriod * CGFloat(i) / CGFloat(hillSteps)
            hillPath.addLine(to: CGPoint(x: x, y: hillY(x)))
        }
        hillPath.addLine(to: CGPoint(x: farPeriod, y: horizonY + u))
        hillPath.closeSubpath()

        func addPolygon(_ points: [CGPoint]) {
            guard let first = points.first else { return }
            hillPath.move(to: first)
            for point in points.dropFirst() { hillPath.addLine(to: point) }
            hillPath.closeSubpath()
        }

        var treeRandom = SplashRandom(seed: 11)
        for _ in 0..<46 {
            let x = treeRandom.next() * farPeriod
            let foot = hillY(x) + base * 0.004
            let height = base * (0.020 + treeRandom.next() * 0.034)
            let half = height * 0.30
            addPolygon([CGPoint(x: x - half, y: foot), CGPoint(x: x, y: foot - height * 0.72), CGPoint(x: x + half, y: foot)])
            addPolygon([
                CGPoint(x: x - half * 0.7, y: foot - height * 0.38),
                CGPoint(x: x, y: foot - height),
                CGPoint(x: x + half * 0.7, y: foot - height * 0.38),
            ])
        }

        // Kleines Dorf mit Kirchturm; ein paar Fenster brennen noch.
        let unit = base * 0.01
        var houseX = w * 0.14
        var houseRandom = SplashRandom(seed: 5)
        for index in 0..<7 {
            let width = unit * (3.0 + houseRandom.next() * 2.2)
            let wall = unit * (1.7 + houseRandom.next() * 1.2)
            let roof = unit * (1.1 + houseRandom.next() * 0.8)
            let foot = hillY(houseX + width / 2) + unit * 0.6
            addPolygon([
                CGPoint(x: houseX, y: foot),
                CGPoint(x: houseX, y: foot - wall),
                CGPoint(x: houseX + width / 2, y: foot - wall - roof),
                CGPoint(x: houseX + width, y: foot - wall),
                CGPoint(x: houseX + width, y: foot),
            ])
            if index != 2 {
                windowList.append(CGRect(x: houseX + width * 0.22, y: foot - wall * 0.78, width: unit * 0.55, height: unit * 0.62))
                if houseRandom.next() > 0.45 {
                    windowList.append(CGRect(x: houseX + width * 0.62, y: foot - wall * 0.78, width: unit * 0.55, height: unit * 0.62))
                }
            }
            if index == 3 {
                let towerX = houseX + width + unit * 0.8
                addPolygon([
                    CGPoint(x: towerX, y: foot),
                    CGPoint(x: towerX, y: foot - unit * 5.2),
                    CGPoint(x: towerX + unit * 0.9, y: foot - unit * 8.4),
                    CGPoint(x: towerX + unit * 1.8, y: foot - unit * 5.2),
                    CGPoint(x: towerX + unit * 1.8, y: foot),
                ])
                windowList.append(CGRect(x: towerX + unit * 0.62, y: foot - unit * 4.4, width: unit * 0.5, height: unit * 0.7))
                houseX += unit * 2.8
            }
            houseX += width + unit * (0.5 + houseRandom.next() * 2.4)
        }
        hills = hillPath
        windows = windowList

        // Gras im Vordergrund.
        var grassPath = Path()
        var grassRandom = SplashRandom(seed: 23)
        let blades = 84
        let baseline = metrics.roadNearY + 5.5 * u
        let step = w / CGFloat(blades)
        grassPath.move(to: CGPoint(x: 0, y: h))
        grassPath.addLine(to: CGPoint(x: 0, y: baseline))
        for i in 0..<blades {
            let x = CGFloat(i) * step
            let height = (1.6 + grassRandom.next() * grassRandom.next() * 8.5) * u
            let lean = (grassRandom.next() - 0.35) * 2.4 * u
            grassPath.addLine(to: CGPoint(x: x + step * 0.5 + lean, y: baseline - height))
            grassPath.addLine(to: CGPoint(x: x + step, y: baseline))
        }
        grassPath.addLine(to: CGPoint(x: w, y: h))
        grassPath.closeSubpath()
        grass = grassPath
    }

    /// Zeichnet eine periodische Ebene so oft nebeneinander, dass die Fläche gefüllt ist.
    private func tiled(_ context: GraphicsContext, shift: CGFloat, period: CGFloat, _ block: (GraphicsContext) -> Void) {
        var x = shift.truncatingRemainder(dividingBy: period) - period
        while x < w {
            var tile = context
            tile.translateBy(x: x, y: 0)
            block(tile)
            x += period
        }
    }

    func drawSky(_ context: GraphicsContext, time: CGFloat, p: CGFloat) {
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(SplashPalette.background))
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: horizonY + 1)),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: SplashPalette.skyTop, location: 0),
                    .init(color: SplashPalette.skyMid, location: 0.58),
                    .init(color: SplashPalette.skyHorizon, location: 1),
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: horizonY)
            )
        )

        // Markenfarbenes Leuchten am Horizont (flach gedrückter Radialverlauf).
        var aurora = context
        aurora.translateBy(x: w / 2, y: horizonY)
        aurora.scaleBy(x: 1, y: 0.30)
        aurora.translateBy(x: -w / 2, y: -horizonY)
        aurora.splashCircle(
            w * 0.42, horizonY, w * 0.85,
            .radialGradient(
                Gradient(colors: [AppColor.cyan.opacity(0.26), AppColor.volt.opacity(0.07), .clear]),
                center: CGPoint(x: w * 0.42, y: horizonY), startRadius: 0, endRadius: w * 0.85
            )
        )

        for star in stars {
            let twinkle = 0.55 + 0.45 * sin(time * star.rate + star.phase)
            context.splashCircle(star.x, star.y, star.radius, Color.white.opacity(star.alpha * twinkle))
        }

        // Sternschnuppe früh in der Fahrt.
        let shoot = (p - 0.10) / 0.15
        if shoot >= 0, shoot <= 1 {
            let head = CGPoint(x: SplashMath.lerp(w * 0.66, w * 0.30, shoot), y: SplashMath.lerp(h * 0.075, h * 0.150, shoot))
            let tail = CGPoint(x: head.x + w * 0.13, y: head.y - h * 0.027)
            let alpha = sin(.pi * shoot)
            var streak = Path()
            streak.move(to: head)
            streak.addLine(to: tail)
            context.stroke(
                streak,
                with: .linearGradient(Gradient(colors: [Color.white.opacity(0.9 * alpha), .clear]), startPoint: head, endPoint: tail),
                style: StrokeStyle(lineWidth: 0.42 * u, lineCap: .round)
            )
            context.splashCircle(head.x, head.y, 0.42 * u, Color.white.opacity(alpha))
        }

        // Mond mit Hof und Kratern.
        context.splashCircle(
            moonCenter.x, moonCenter.y, moonRadius * 6,
            .radialGradient(
                Gradient(colors: [SplashPalette.moon.opacity(0.22), SplashPalette.moon.opacity(0.05), .clear]),
                center: moonCenter, startRadius: 0, endRadius: moonRadius * 6
            )
        )
        context.splashCircle(moonCenter.x, moonCenter.y, moonRadius, SplashPalette.moon)
        context.splashCircle(moonCenter.x - moonRadius * 0.32, moonCenter.y - moonRadius * 0.22, moonRadius * 0.24, SplashPalette.moonShade.opacity(0.55))
        context.splashCircle(moonCenter.x + moonRadius * 0.30, moonCenter.y + moonRadius * 0.18, moonRadius * 0.16, SplashPalette.moonShade.opacity(0.45))
        context.splashCircle(moonCenter.x - moonRadius * 0.05, moonCenter.y + moonRadius * 0.48, moonRadius * 0.11, SplashPalette.moonShade.opacity(0.40))
    }

    func drawLandscape(_ context: GraphicsContext, scroll: CGFloat) {
        tiled(context, shift: scroll * 0.05, period: farPeriod) { tile in
            tile.fill(mountains, with: .color(SplashPalette.mountainFar))
            tile.stroke(mountainRidge, with: .color(SplashPalette.mountainRim.opacity(0.75)), lineWidth: 0.28 * u)
        }
        // Dunst über dem Horizont.
        let hazeTop = horizonY - base * 0.16
        context.fill(
            Path(CGRect(x: 0, y: hazeTop, width: w, height: base * 0.16 + 1)),
            with: .linearGradient(
                Gradient(colors: [.clear, SplashPalette.skyHorizon.opacity(0.62)]),
                startPoint: CGPoint(x: 0, y: hazeTop), endPoint: CGPoint(x: 0, y: horizonY)
            )
        )
        tiled(context, shift: scroll * 0.14, period: farPeriod) { tile in
            tile.fill(hills, with: .color(SplashPalette.hillNear))
            for window in windows {
                tile.splashCircle(window.midX, window.midY, window.width * 2.2, SplashPalette.windowWarm.opacity(0.16))
                tile.fill(Path(window), with: .color(SplashPalette.windowWarm.opacity(0.92)))
            }
        }
    }

    func drawRoad(_ context: GraphicsContext, scroll: CGFloat, mopedX: CGFloat) {
        context.fill(
            Path(CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: SplashPalette.asphaltFar, location: 0),
                    .init(color: SplashPalette.asphaltNear, location: 0.34),
                    .init(color: SplashPalette.background, location: 0.55),
                    .init(color: SplashPalette.background, location: 1),
                ]),
                startPoint: CGPoint(x: 0, y: horizonY), endPoint: CGPoint(x: 0, y: horizonY + 62 * u)
            )
        )
        context.fill(
            Path(CGRect(x: 0, y: horizonY, width: w, height: 6 * u)),
            with: .linearGradient(
                Gradient(colors: [AppColor.cyan.opacity(0.16), .clear]),
                startPoint: CGPoint(x: 0, y: horizonY), endPoint: CGPoint(x: 0, y: horizonY + 6 * u)
            )
        )
        context.splashLine(0, horizonY + 0.7 * u, w, horizonY + 0.7 * u, SplashPalette.roadMarking.opacity(0.26), 0.42 * u, cap: .butt)

        // Leitpfosten am gegenüberliegenden Fahrbahnrand; der Reflektor blitzt im Scheinwerferlicht auf.
        let postSpacing = w * 0.47
        var postX = (scroll + w * 0.12).truncatingRemainder(dividingBy: postSpacing) - postSpacing
        while postX < w + postSpacing {
            drawPost(context, x: postX, mopedX: mopedX)
            postX += postSpacing
        }

        let lampSpacing = w * 0.94
        var lampX = (scroll + w * 0.30).truncatingRemainder(dividingBy: lampSpacing) - lampSpacing
        while lampX < w + lampSpacing {
            drawLamp(context, x: lampX)
            lampX += lampSpacing
        }

        // Mittelstreifen (läuft mit der Straße) und durchgezogene Randlinie vorn.
        let dashPeriod = w * 0.36
        let dashLength = dashPeriod * 0.40
        let dashY = m.groundY - 3.4 * u
        var dashX = scroll.truncatingRemainder(dividingBy: dashPeriod) - dashPeriod
        while dashX < w {
            context.splashLine(dashX, dashY, dashX + dashLength, dashY, SplashPalette.roadMarking.opacity(0.34), 0.62 * u)
            dashX += dashPeriod
        }
        context.splashLine(0, m.roadNearY - 2 * u, w, m.roadNearY - 2 * u, SplashPalette.roadMarking.opacity(0.22), 1.05 * u, cap: .butt)
    }

    private func drawPost(_ context: GraphicsContext, x: CGFloat, mopedX: CGFloat) {
        let top = horizonY - 7.6 * u
        context.splashRoundRect(x - 0.8 * u, top, 1.6 * u, 8.4 * u, 0.5 * u, SplashPalette.postWhite.opacity(0.72))
        context.fill(Path(CGRect(x: x - 0.8 * u, y: top + 1.2 * u, width: 1.6 * u, height: 2.6 * u)), with: .color(SplashPalette.rubber))
        // Abstand vor dem Scheinwerfer (Moped fährt nach links, Lampe sitzt ~30 u links der Mitte).
        let ahead = (mopedX - 30 * u - x) / u
        let glint: CGFloat = (ahead >= 0 && ahead <= 90) ? 1 - ahead / 90 : 0
        context.fill(
            Path(CGRect(x: x - 0.45 * u, y: top + 1.7 * u, width: 0.9 * u, height: 1.6 * u)),
            with: .color(Color.white.opacity(0.55 + 0.45 * glint))
        )
        if glint > 0 {
            var light = context
            light.blendMode = .plusLighter
            light.splashCircle(x, top + 2.5 * u, 3.4 * u * glint + u, SplashPalette.headlight.opacity(0.50 * glint))
        }
    }

    private func drawLamp(_ context: GraphicsContext, x: CGFloat) {
        let top = horizonY - lampHeight
        var light = context
        light.blendMode = .plusLighter

        // Lichtkegel und Lichtfleck auf der Fahrbahn.
        var cone = light
        cone.translateBy(x: x - lampArm, y: top)
        cone.fill(
            lampCone,
            with: .linearGradient(
                Gradient(colors: [SplashPalette.lampWarm.opacity(0.17), SplashPalette.lampWarm.opacity(0.03)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: lampHeight + 9 * u)
            )
        )
        var pool = light
        pool.translateBy(x: x - lampArm, y: m.groundY - u)
        pool.scaleBy(x: 1, y: 0.19)
        pool.splashCircle(
            0, 0, 36 * u,
            .radialGradient(
                Gradient(colors: [SplashPalette.lampWarm.opacity(0.26), .clear]),
                center: .zero, startRadius: 0, endRadius: 36 * u
            )
        )

        // Mast mit Ausleger.
        let pole = SplashPalette.lampPole
        context.splashLine(x, horizonY + 0.6 * u, x, top + 2.5 * u, pole, 1.1 * u)
        context.splashLine(x, top + 2.5 * u, x - lampArm * 0.45, top + 0.3 * u, pole, 0.9 * u)
        context.splashLine(x - lampArm * 0.45, top + 0.3 * u, x - lampArm - 2.2 * u, top - 0.1 * u, pole, 1.2 * u)

        var head = light
        head.translateBy(x: x - lampArm, y: top + 0.5 * u)
        head.splashCircle(
            0, 0, 34 * u,
            .radialGradient(
                Gradient(colors: [SplashPalette.lampWarm.opacity(0.17), .clear]),
                center: .zero, startRadius: 0, endRadius: 34 * u
            )
        )
        head.splashCircle(
            0, 0, 9 * u,
            .radialGradient(
                Gradient(colors: [SplashPalette.lampWarm.opacity(0.95), SplashPalette.lampWarm.opacity(0.22), .clear]),
                center: .zero, startRadius: 0, endRadius: 9 * u
            )
        )
        var bulb = context
        bulb.translateBy(x: x - lampArm, y: top + 0.5 * u)
        bulb.splashRoundRect(-2.2 * u, -0.1 * u, 4.4 * u, 0.9 * u, 0.45 * u, Color.white)
    }

    func drawForeground(_ context: GraphicsContext, scroll: CGFloat) {
        tiled(context, shift: scroll * 1.85, period: grassPeriod) { tile in
            tile.fill(grass, with: .color(SplashPalette.background))
        }
    }
}
