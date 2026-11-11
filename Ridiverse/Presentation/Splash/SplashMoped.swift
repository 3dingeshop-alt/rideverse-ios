import SwiftUI

/// Simson S51 mit Fahrer als Vektor-Illustration, Fahrtrichtung links. Gezeichnet wird in einem
/// Einheitenraster (1 u ≈ 1/104 der Mopedlänge): Vorderachse (16, 42), Hinterachse (86, 42),
/// Fahrbahn bei y = 54. Pfade entstehen einmal, nicht pro Bild. Gegenstück zu `SplashMoped.kt`.
final class SplashMoped {
    private static let groundY: CGFloat = 54
    private static let beamLength: CGFloat = 98
    private static let reflectionDepth: CGFloat = 34
    private static let reflectionSquash: CGFloat = 0.62
    private static let spokes = 18
    private static let smokePuffs = 9
    private static let dustMotes = 14

    private let front = CGPoint(x: 16, y: 42)
    private let rear = CGPoint(x: 86, y: 42)
    private let lens = CGPoint(x: 18.4, y: 15.2)
    private let tailLamp = CGPoint(x: 98.8, y: 32.9)
    private let exhaustTip = CGPoint(x: 103.5, y: 45)

    private let tank: Path
    private let seat: Path
    private let sideCover: Path
    private let exhaustHeader: Path
    private let headlightShell: Path
    private let visor: Path
    private let boot: Path

    private let rimGradient = Gradient(colors: [
        SplashPalette.chrome, SplashPalette.chromeDark, SplashPalette.chrome, SplashPalette.chromeMid,
        SplashPalette.chromeDark, SplashPalette.chrome,
    ])

    init() {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

        var tank = Path()
        tank.move(to: point(29.5, 18.5))
        tank.addCurve(to: point(51, 14.6), control1: point(30.5, 14.2), control2: point(40, 12.6))
        tank.addCurve(to: point(55.5, 24.5), control1: point(54.5, 15.4), control2: point(56, 19))
        tank.addCurve(to: point(33.5, 26.5), control1: point(49, 27.5), control2: point(39, 28))
        tank.addCurve(to: point(29.5, 18.5), control1: point(30.5, 25.2), control2: point(28.8, 22))
        tank.closeSubpath()
        self.tank = tank

        var seat = Path()
        seat.move(to: point(53, 14.2))
        seat.addCurve(to: point(90, 13.2), control1: point(60, 12.6), control2: point(80, 12.4))
        seat.addCurve(to: point(90.5, 18.6), control1: point(92.5, 13.6), control2: point(92.8, 17.6))
        seat.addLine(to: point(55.5, 19.2))
        seat.addCurve(to: point(53, 14.2), control1: point(53, 18.8), control2: point(52, 16))
        seat.closeSubpath()
        self.seat = seat

        var cover = Path()
        cover.move(to: point(56, 23))
        cover.addLine(to: point(73.5, 23))
        cover.addCurve(to: point(68.5, 35.5), control1: point(74.5, 28), control2: point(72, 33.5))
        cover.addLine(to: point(58.5, 35.5))
        cover.addCurve(to: point(56, 23), control1: point(56.3, 33), control2: point(55.5, 27))
        cover.closeSubpath()
        sideCover = cover

        var header = Path()
        header.move(to: point(39.6, 37.2))
        header.addCurve(to: point(45.5, 48), control1: point(36.2, 41.5), control2: point(38.6, 47.6))
        header.addLine(to: point(62, 47.6))
        exhaustHeader = header

        var shell = Path()
        shell.move(to: point(20, 10.6))
        shell.addCurve(to: point(28.4, 15.2), control1: point(27, 10.4), control2: point(28.4, 13))
        shell.addCurve(to: point(20, 19.8), control1: point(28.4, 17.6), control2: point(27, 20))
        shell.closeSubpath()
        headlightShell = shell

        var visor = Path()
        visor.move(to: point(45.6, -18))
        visor.addCurve(to: point(47.8, -10.9), control1: point(44.9, -15.4), control2: point(45.6, -12.6))
        visor.addLine(to: point(52, -12.6))
        visor.addCurve(to: point(50.8, -18.2), control1: point(52.6, -14.6), control2: point(52.2, -16.6))
        visor.closeSubpath()
        self.visor = visor

        var boot = Path()
        boot.move(to: point(54.6, 43.4))
        boot.addLine(to: point(59.8, 43.2))
        boot.addLine(to: point(60.4, 49))
        boot.addLine(to: point(51.6, 49.4))
        boot.addCurve(to: point(54.8, 46.4), control1: point(51.4, 47.6), control2: point(53, 46.6))
        boot.closeSubpath()
        self.boot = boot
    }

    private func verticalGradient(_ stops: [(Color, CGFloat)], from startY: CGFloat, to endY: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(stops: stops.map { Gradient.Stop(color: $0.0, location: $0.1) }),
            startPoint: CGPoint(x: 0, y: startY),
            endPoint: CGPoint(x: 0, y: endY)
        )
    }

    func drawRide(_ context: GraphicsContext, metrics m: SplashMetrics, pose: SplashMopedPose) {
        let u = m.u
        let ground = Self.groundY
        let left = pose.centerX - 52 * u
        let bob = sin(pose.distance / u * 0.085) * 0.26 * u
        let top = m.groundY - ground * u + bob
        let pitch = pose.pitchDegrees
        let wheelDegrees = -(pose.distance / (12 * u)) * (180 / .pi)
        let pivot = CGPoint(x: rear.x, y: ground)

        // Punkt im Einheitenraster → Bildschirm (inkl. Nicken um den Hinterrad-Aufstandspunkt).
        let rad = pitch * .pi / 180
        let cosP = cos(rad)
        let sinP = sin(rad)
        func toScreen(_ p: CGPoint) -> CGPoint {
            let dx = p.x - rear.x
            let dy = p.y - ground
            let x = left + (rear.x + dx * cosP - dy * sinP) * u
            let y = top + (ground + dx * sinP + dy * cosP) * u
            return CGPoint(x: x, y: y)
        }
        let lensPx = toScreen(lens)
        let tailPx = toScreen(tailLamp)
        let tipPx = toScreen(exhaustTip)

        var light = context
        light.blendMode = .plusLighter

        // Licht auf der nassen Fahrbahn: Markenschein unter dem Moped, Scheinwerferfleck davor.
        var glow = light
        glow.translateBy(x: pose.centerX, y: m.groundY)
        glow.scaleBy(x: u, y: u * 0.16)
        glow.splashCircle(
            0, 0, 62,
            .radialGradient(
                Gradient(colors: [AppColor.cyan.opacity(0.22), AppColor.volt.opacity(0.05), .clear]),
                center: .zero, startRadius: 0, endRadius: 62
            )
        )
        var roadPool = light
        roadPool.translateBy(x: lensPx.x - 56 * u, y: m.groundY + 1.5 * u)
        roadPool.scaleBy(x: u, y: u * 0.15)
        roadPool.splashCircle(
            0, 0, 48,
            .radialGradient(
                Gradient(colors: [SplashPalette.headlight.opacity(0.34), .clear]),
                center: .zero, startRadius: 0, endRadius: 48
            )
        )

        // Spiegelung auf dem nassen Asphalt: gespiegelt, gestaucht, nach unten ausgeblendet.
        let depth = Self.reflectionDepth * u
        var reflection = context
        reflection.clipToLayer(opacity: 0.26) { mask in
            mask.fill(
                Path(CGRect(x: 0, y: m.groundY, width: m.w, height: depth)),
                with: .linearGradient(
                    Gradient(colors: [.black, .clear]),
                    startPoint: CGPoint(x: 0, y: m.groundY), endPoint: CGPoint(x: 0, y: m.groundY + depth)
                )
            )
        }
        reflection.translateBy(x: left, y: m.groundY + ground * u * Self.reflectionSquash)
        reflection.scaleBy(x: u, y: -u * Self.reflectionSquash)
        let mirrored = reflection.splashRotated(pitch, around: pivot)
        drawMoped(mirrored, wheelDegrees: wheelDegrees, speed: pose.speed)
        drawRider(mirrored)

        context.fill(
            Path(ellipseIn: CGRect(x: left + 5 * u, y: m.groundY - 1.4 * u, width: 98 * u, height: 4.2 * u)),
            with: .color(Color.black.opacity(0.55))
        )

        // Zweitakt-Fahne: Wölkchen lösen sich am Auspuff und bleiben in der Luft zurück.
        for k in 0..<Self.smokePuffs {
            let age = SplashMath.fract(pose.time * 1.5 + CGFloat(k) / CGFloat(Self.smokePuffs))
            let drift = age * (20 + 46 * pose.speed) * u
            let wobble = sin(age * 7 + CGFloat(k)) * 0.8
            let rise = (age * age * 9 + wobble) * u
            let fade = (1 - age) * (1 - age)
            context.splashCircle(
                tipPx.x + 1.5 * u + drift, tipPx.y - rise, (1.3 + age * 6.2) * u,
                SplashPalette.smoke.opacity(0.24 * fade)
            )
        }

        // Rücklicht zieht bei Tempo einen Lichtschweif (Langzeitbelichtung).
        let trail = (8 + 110 * pose.speed) * u
        var trailLayer = light
        trailLayer.translateBy(x: tailPx.x, y: tailPx.y)
        trailLayer.scaleBy(x: trail, y: u)
        trailLayer.fill(
            Path(CGRect(x: 0, y: -0.55, width: 1, height: 1.1)),
            with: .linearGradient(
                Gradient(colors: [SplashPalette.tailLight.opacity(0.70), .clear]),
                startPoint: .zero, endPoint: CGPoint(x: 1, y: 0)
            )
        )

        var bike = context
        bike.translateBy(x: left, y: top)
        bike.scaleBy(x: u, y: u)
        let pitched = bike.splashRotated(pitch, around: pivot)
        drawMoped(pitched, wheelDegrees: wheelDegrees, speed: pose.speed)
        drawRider(pitched)

        var tail = light
        tail.translateBy(x: tailPx.x, y: tailPx.y)
        tail.scaleBy(x: u, y: u)
        tail.splashCircle(
            0, 0, 8,
            .radialGradient(
                Gradient(colors: [SplashPalette.tailLight.opacity(0.75), .clear]),
                center: .zero, startRadius: 0, endRadius: 8
            )
        )

        // Scheinwerfer: weicher Lichtkegel, darin Staub, darüber Blendstern und Streulicht.
        var lamp = light
        lamp.translateBy(x: lensPx.x, y: lensPx.y)
        lamp.scaleBy(x: u, y: u)
        lamp.rotate(by: .degrees(Double(pitch)))
        drawBeam(lamp)

        for k in 0..<Self.dustMotes {
            let seed = CGFloat(k)
            let along = 6 + SplashMath.fract(seed * 0.618 + pose.distance / u / 64) * 58
            let spread = (SplashMath.fract(seed * 0.379) - 0.30) * (3 + along * 0.40)
            let shimmer = 0.5 + 0.5 * sin(pose.time * 6 + seed * 1.7)
            let alpha = 0.55 * shimmer * (1 - along / 70)
            lamp.splashCircle(-along, spread, 0.22 + 0.16 * SplashMath.fract(seed * 0.77), SplashPalette.headlight.opacity(alpha))
        }
        lamp.splashCircle(
            0, 0, 12,
            .radialGradient(
                Gradient(colors: [Color.white.opacity(0.95), SplashPalette.headlight.opacity(0.45), .clear]),
                center: .zero, startRadius: 0, endRadius: 12
            )
        )
        lamp.fill(
            Path(CGRect(x: -30, y: -0.28, width: 60, height: 0.56)),
            with: .linearGradient(
                Gradient(colors: [.clear, SplashPalette.flare.opacity(0.75), .clear]),
                startPoint: CGPoint(x: -30, y: 0), endPoint: CGPoint(x: 30, y: 0)
            )
        )
    }

    /// Lichtkegel: radialer Helligkeitsabfall, per Winkelmaske (weiche Ränder) auf den Kegel begrenzt.
    /// Winkelverlauf wie auf Android: 0 = 3 Uhr, im Uhrzeigersinn; die Mitte des Kegels zeigt nach links (172°).
    private func drawBeam(_ lamp: GraphicsContext) {
        let length = Self.beamLength
        let bounds = CGRect(x: -length, y: -length * 0.6, width: length, height: length * 1.32)
        var beam = lamp
        beam.clipToLayer { mask in
            mask.fill(
                Path(bounds.insetBy(dx: -6, dy: -6)),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: 0.384),
                        .init(color: Color.black.opacity(0.55), location: 0.432),
                        .init(color: .black, location: 0.478),
                        .init(color: Color.black.opacity(0.55), location: 0.524),
                        .init(color: .clear, location: 0.572),
                        .init(color: .clear, location: 1),
                    ]),
                    center: .zero,
                    angle: .zero
                )
            )
        }
        beam.fill(
            Path(bounds),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: SplashPalette.headlight.opacity(0.90), location: 0),
                    .init(color: SplashPalette.headlight.opacity(0.46), location: 0.28),
                    .init(color: SplashPalette.headlight.opacity(0.14), location: 0.68),
                    .init(color: .clear, location: 1),
                ]),
                center: .zero, startRadius: 0, endRadius: length
            )
        )
    }

    private func drawMoped(_ c: GraphicsContext, wheelDegrees: CGFloat, speed: CGFloat) {
        drawWheel(c, center: rear, degrees: wheelDegrees, speed: speed)
        drawWheel(c, center: front, degrees: wheelDegrees, speed: speed)

        // Schwinge, Kettenschutz, Federbein.
        c.splashLine(60, 39.5, 86, 42, SplashPalette.engineDark, 2)
        c.splashLine(60, 37.6, 84, 40.2, SplashPalette.rubber, 2.6)
        c.splashLine(82.5, 40.5, 78.6, 23, SplashPalette.chromeMid, 1.1)
        for i in 0...6 {
            let t = 0.14 + CGFloat(i) * 0.105
            let cx = SplashMath.lerp(82.5, 78.6, t)
            let cy = SplashMath.lerp(40.5, 23, t)
            c.splashLine(cx - 1.46, cy + 0.33, cx + 1.46, cy - 0.33, SplashPalette.chrome, 0.62)
        }

        // Rahmen.
        c.splashLine(28, 17.5, 52, 31, SplashPalette.bodyDark, 2.4)
        c.splashLine(41, 26.5, 46.5, 35.5, SplashPalette.engineDark, 1.5)
        c.splashLine(56.5, 22, 60, 38.5, SplashPalette.engineDark, 1.9)

        // Hinterer Kotflügel, Gepäckträger, Rücklicht.
        c.splashArc(rear.x, rear.y, 13.7, 196, 150, SplashPalette.body, 1.9)
        c.splashLine(89, 16.6, 101.5, 16.6, SplashPalette.chromeMid, 0.8)
        c.splashLine(101.5, 16.6, 98.6, 30.6, SplashPalette.chromeMid, 0.8)
        c.splashLine(94, 16.6, 93, 22, SplashPalette.chromeMid, 0.7)
        c.splashRoundRect(97.2, 31.2, 3.2, 3.4, 1, SplashPalette.tailLight)

        // Motor: liegender Rippenzylinder, Kurbelgehäuse, Kupplungsdeckel, Vergaser.
        let cylinder = c.splashRotated(24, around: CGPoint(x: 48.5, y: 36.8))
        cylinder.splashRoundRect(38.2, 33.4, 10.6, 6.8, 0.8, SplashPalette.engineDark)
        for i in 0...5 {
            let x = 39.6 + CGFloat(i) * 1.55
            cylinder.splashLine(x, 32.9, x, 40.7, SplashPalette.engineLight, 0.62, cap: .butt)
        }
        cylinder.splashRoundRect(36.2, 33.8, 2.3, 6, 0.6, SplashPalette.engine)
        cylinder.splashLine(36.2, 36.8, 34.4, 36.8, SplashPalette.postWhite, 0.9)
        cylinder.splashLine(34.2, 36.8, 33.4, 36.8, SplashPalette.rubber, 1.2)

        c.splashRoundRect(
            46.5, 35, 18.5, 12.2, 4.2,
            verticalGradient([(SplashPalette.engineLight, 0), (SplashPalette.engine, 0.45), (SplashPalette.engineDark, 1)], from: 35, to: 47.2)
        )
        c.splashCircle(58.2, 41.4, 5.3, SplashPalette.engineLight)
        c.splashRing(58.2, 41.4, 5.3, .color(SplashPalette.engineDark), 0.45)
        c.splashCircle(58.2, 41.4, 3.4, SplashPalette.engine)
        c.splashCircle(58.2, 41.4, 0.8, SplashPalette.chrome)
        c.splashCircle(50.4, 42.6, 2.4, SplashPalette.engineDark)
        c.splashCircle(50.4, 42.6, 1.5, SplashPalette.engineLight)
        c.splashRoundRect(60.5, 30.6, 4.6, 4.2, 1, SplashPalette.engineLight)
        c.splashLine(53.2, 48.8, 58.6, 48.8, SplashPalette.rubber, 1.7)

        // Auspuff: Krümmer und verchromter Schalldämpfer mit Glanzlinie.
        c.stroke(exhaustHeader, with: .color(SplashPalette.chromeMid), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
        c.stroke(exhaustHeader, with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: 0.45, lineCap: .round))
        let muffler = c.splashRotated(-2.2, around: CGPoint(x: 61, y: 47.4))
        muffler.splashRoundRect(
            60.5, 45, 40, 4.8, 2.4,
            verticalGradient(
                [(SplashPalette.chromeMid, 0), (Color.white, 0.22), (SplashPalette.chromeMid, 0.5), (SplashPalette.chromeDark, 1)],
                from: 45, to: 49.8
            )
        )
        muffler.splashRoundRect(99.6, 46.2, 3.6, 2.2, 0.8, SplashPalette.chromeDark)

        // Vorderer Kotflügel, Gabel mit Faltenbalg.
        c.splashArc(front.x, front.y, 13.5, 212, 122, SplashPalette.body, 1.9)
        c.splashLine(16, 42, 20.8, 29.6, SplashPalette.chrome, 2)
        c.splashLine(16.3, 40, 20.4, 29.8, Color.white.opacity(0.6), 0.45)
        c.splashLine(20.8, 29.6, 26.6, 15.2, SplashPalette.rubber, 2.7)

        // Tank mit Glanzkante und Kniekissen, Sitzbank, Seitendeckel.
        c.fill(
            tank,
            with: verticalGradient([(SplashPalette.bodyLight, 0), (SplashPalette.body, 0.42), (SplashPalette.bodyDark, 1)], from: 13, to: 28)
        )
        c.splashLine(33.5, 15.9, 47.5, 15.1, Color.white.opacity(0.42), 0.7)
        c.fill(Path(ellipseIn: CGRect(x: 42, y: 19.6, width: 9.5, height: 5.2)), with: .color(SplashPalette.rubber.opacity(0.92)))
        c.splashRoundRect(55, 18.6, 37.5, 3.6, 1.6, SplashPalette.body)
        c.fill(
            seat,
            with: verticalGradient([(SplashPalette.seatLight, 0), (SplashPalette.seat, 0.45), (SplashPalette.seat, 1)], from: 12.4, to: 19.2)
        )
        c.splashLine(56.5, 18.5, 90, 18, SplashPalette.seatLight, 0.4)
        c.fill(sideCover, with: verticalGradient([(SplashPalette.body, 0), (SplashPalette.bodyDark, 1)], from: 23, to: 37))
        c.splashCircle(64.5, 29, 0.9, SplashPalette.chrome)

        // Scheinwerfer, Tacho, Lenker, Spiegel.
        c.fill(headlightShell, with: .color(SplashPalette.rubber))
        c.splashLine(20.1, 10.6, 20.1, 19.8, SplashPalette.chrome, 1.3)
        c.fill(Path(ellipseIn: CGRect(x: 17.4, y: 11, width: 3.2, height: 8.4)), with: .color(SplashPalette.headlight))
        c.splashCircle(26.2, 9.6, 2, SplashPalette.rubber)
        c.splashRing(26.2, 9.6, 2, .color(SplashPalette.chromeMid), 0.4)
        c.splashLine(27.4, 13.4, 30.4, 7.6, SplashPalette.chromeMid, 1.3)
        c.splashLine(31.2, 7.2, 33.4, 1.6, SplashPalette.chromeMid, 0.55)
        let mirror = Path(ellipseIn: CGRect(x: 31.5, y: -1.8, width: 4.4, height: 3.5))
        c.fill(mirror, with: .color(SplashPalette.engineDark))
        c.stroke(mirror, with: .color(SplashPalette.chromeMid), lineWidth: 0.4)
        c.splashLine(29.6, 7.3, 34.4, 6.9, SplashPalette.boot, 2.3)
    }

    private func drawRider(_ c: GraphicsContext) {
        // Bein und Stiefel auf der Fußraste.
        c.splashLine(67.5, 12.2, 52.5, 20, SplashPalette.trousers, 7.6)
        c.splashLine(52.5, 20.5, 57, 43.6, SplashPalette.trousers, 5.4)
        c.fill(boot, with: .color(SplashPalette.boot))

        // Oberkörper mit Mondlicht-Kante am Rücken und Marken-Streifen.
        c.splashLine(66.5, 8.5, 56, -8, SplashPalette.jacket, 10.5)
        c.splashLine(71.2, 5.2, 60.8, -11.2, AppColor.cyan.opacity(0.55), 0.55)
        c.splashLine(63.4, 6.8, 53.6, -8.6, AppColor.volt, 0.9)

        // Arm zum Lenker, Handschuh.
        c.splashLine(56.5, -7.5, 46, 3.8, SplashPalette.jacketLight, 4.8)
        c.splashLine(46, 3.8, 34.6, 6.9, SplashPalette.jacketLight, 3.9)
        c.splashCircle(33.4, 7, 2.2, SplashPalette.boot)

        // Helm mit Visier und Volt-Streifen.
        c.splashCircle(54.2, -10.4, 2.8, SplashPalette.jacket)
        c.splashCircle(
            51.3, -15.8, 6.1,
            .radialGradient(
                Gradient(colors: [Color.white, SplashPalette.helmet, SplashPalette.helmetShade]),
                center: CGPoint(x: 49.6, y: -18.4), startRadius: 0, endRadius: 9.5
            )
        )
        c.splashArc(51.3, -15.8, 4.6, 205, 125, AppColor.volt, 1)
        c.fill(visor, with: .color(SplashPalette.visor))
        c.splashLine(46.4, -16.6, 47.1, -13.4, AppColor.cyan.opacity(0.85), 0.5)
    }

    private func drawWheel(_ c: GraphicsContext, center: CGPoint, degrees: CGFloat, speed: CGFloat) {
        let cx = center.x
        let cy = center.y
        c.splashCircle(cx, cy, 12, SplashPalette.tire)
        c.splashRing(cx, cy, 11.75, .color(SplashPalette.tireEdge), 0.5)
        c.splashCircle(cx, cy, 9.5, SplashPalette.wheelWell)

        // Speichen verwischen mit zunehmendem Tempo zu einer Scheibe.
        let spokeColor = SplashPalette.chromeMid.opacity(0.85 - 0.55 * speed)
        let baseAngle = degrees * .pi / 180
        var spokePath = Path()
        for i in 0..<Self.spokes {
            let a = baseAngle + 2 * .pi * CGFloat(i) / CGFloat(Self.spokes)
            spokePath.move(to: CGPoint(x: cx + 2.4 * cos(a + 0.5), y: cy + 2.4 * sin(a + 0.5)))
            spokePath.addLine(to: CGPoint(x: cx + 8.7 * cos(a), y: cy + 8.7 * sin(a)))
        }
        c.stroke(spokePath, with: .color(spokeColor), lineWidth: 0.3)
        if speed > 0 { c.splashCircle(cx, cy, 8.7, SplashPalette.chromeMid.opacity(0.14 * speed)) }

        c.splashRing(cx, cy, 9, .conicGradient(rimGradient, center: center, angle: .zero), 1.15)
        // Glanzlichter stehen still – sie gehören zur Lichtquelle, nicht zum Rad.
        c.splashArc(cx, cy, 9, 212, 30, Color.white.opacity(0.75), 0.5)
        c.splashCircle(cx, cy, 3.2, SplashPalette.chromeDark)
        c.splashCircle(cx, cy, 2.2, SplashPalette.chrome)
        c.splashCircle(cx, cy, 0.8, SplashPalette.engineDark)
    }
}
