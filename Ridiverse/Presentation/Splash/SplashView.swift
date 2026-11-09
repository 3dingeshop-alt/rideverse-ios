import SwiftUI

/// Start-Animation: Eine Simson S51 (als Vektor-Illustration gezeichnet) fährt von rechts nach
/// links durchs Bild. Erst nach Ende der Fahrt wird [onFinished] aufgerufen und die App geht weiter.
/// Gezeichnet wird komplett im Code (kein Bild-Asset nötig, kann also nicht "fehlen").
struct SplashView: View {
    let onFinished: () -> Void

    private let rideDuration: Double = 1.1
    private let holdAfterRide: Double = 0.1
    @State private var startDate = Date()

    var body: some View {
        // Markenmoment: Splash bleibt in beiden Modi dunkel.
        animatedSplash.environment(\.colorScheme, .dark)
    }

    private var animatedSplash: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startDate)
            let progress = CGFloat(min(max(elapsed / rideDuration, 0), 1))
            let wordmarkProgress = min(max((progress - 0.28) / 0.35, 0), 1)
            let wordmarkScale = 0.7 + 0.3 * SplashPainter.easeOutBack(wordmarkProgress)
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x070910), Color(hex: 0x10131A), Color(hex: 0x07080B)], // Markenmoment: Splash bleibt in beiden Modi dunkel
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                Canvas { context, size in
                    SplashPainter.draw(&context, size: size, progress: progress)
                }
                .ignoresSafeArea()

                VStack(spacing: 8) {
                    Text("RIDEVERSE")
                        .font(.system(size: 38, weight: .black))
                        .tracking(6)
                        .foregroundStyle(AppColor.brandGradient)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(VehicleCategory.categoriesSummary)
                        .font(.footnote.weight(.medium))
                        .foregroundColor(AppColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 24)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 140)
                .opacity(Double(wordmarkProgress))
                .scaleEffect(wordmarkScale)
            }
        }
        .onAppear { startDate = Date() }
        .task {
            try? await Task.sleep(nanoseconds: UInt64((rideDuration + holdAfterRide) * 1_000_000_000))
            onFinished()
        }
    }
}

private enum SplashPainter {
    static let bodyOrange = Color(hex: 0xE8731A)
    static let bodyOrangeDark = Color(hex: 0xB85510)
    static let chrome = Color(hex: 0xD9DEE5)
    static let tireBlack = Color(hex: 0x15171B)
    static let rimGrey = Color(hex: 0xB0B6C0)
    static let seatBlack = Color(hex: 0x1B1D22)
    static let engineGrey = Color(hex: 0x4A505B)
    static let headlight = Color(hex: 0xFFF3B0)
    static let tailLight = Color(hex: 0xFF3D4D)

    struct Star {
        let fx: CGFloat
        let fy: CGFloat
        let radius: CGFloat
        let phase: CGFloat
    }

    static let stars: [Star] = [
        Star(fx: 0.08, fy: 0.10, radius: 1.6, phase: 0.0),
        Star(fx: 0.16, fy: 0.22, radius: 1.1, phase: 1.1),
        Star(fx: 0.24, fy: 0.07, radius: 1.8, phase: 2.3),
        Star(fx: 0.33, fy: 0.18, radius: 1.2, phase: 0.6),
        Star(fx: 0.41, fy: 0.05, radius: 1.4, phase: 3.1),
        Star(fx: 0.52, fy: 0.14, radius: 1.0, phase: 1.8),
        Star(fx: 0.61, fy: 0.08, radius: 1.7, phase: 2.7),
        Star(fx: 0.68, fy: 0.20, radius: 1.1, phase: 0.3),
        Star(fx: 0.77, fy: 0.06, radius: 1.5, phase: 1.4),
        Star(fx: 0.85, fy: 0.16, radius: 1.2, phase: 2.0),
        Star(fx: 0.92, fy: 0.09, radius: 1.8, phase: 0.9),
        Star(fx: 0.05, fy: 0.32, radius: 1.0, phase: 2.5),
        Star(fx: 0.14, fy: 0.40, radius: 1.4, phase: 0.4),
        Star(fx: 0.22, fy: 0.46, radius: 1.1, phase: 1.6),
        Star(fx: 0.30, fy: 0.37, radius: 1.6, phase: 2.9),
        Star(fx: 0.38, fy: 0.28, radius: 1.3, phase: 1.0),
        Star(fx: 0.46, fy: 0.44, radius: 1.0, phase: 0.7),
        Star(fx: 0.58, fy: 0.34, radius: 1.3, phase: 1.2),
        Star(fx: 0.70, fy: 0.42, radius: 1.1, phase: 2.1),
        Star(fx: 0.80, fy: 0.36, radius: 1.5, phase: 0.2),
        Star(fx: 0.88, fy: 0.47, radius: 1.2, phase: 1.9),
        Star(fx: 0.95, fy: 0.30, radius: 1.0, phase: 2.6),
    ]

    /// Sanftes Überschwingen fürs Wordmark-Einblenden (0..1 rein, kurzzeitig >1 raus).
    static func easeOutBack(_ t: Double) -> Double {
        let c1 = 1.70158
        let c3 = c1 + 1
        let x = t - 1
        return 1 + c3 * x * x * x + c1 * x * x
    }

    static func drawStars(_ context: inout GraphicsContext, size: CGSize, progress: CGFloat) {
        let cyclePhase = progress * 2 * .pi * 2.5
        for star in stars {
            let twinkle = 0.35 + 0.65 * ((sin(cyclePhase + star.phase) + 1) / 2)
            circle(&context, star.fx * size.width, star.fy * size.height, star.radius, Color.white.opacity(0.55 * twinkle))
        }
    }

    static func line(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    static func rrect(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
    }

    static func circle(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    /// Kreisbogen als Linienzug; Winkel in Grad, 0 = 3 Uhr, positive Richtung = im Uhrzeigersinn.
    static func arc(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ start: CGFloat, _ sweep: CGFloat, _ color: Color, _ width: CGFloat) {
        var path = Path()
        let steps = max(Int(sweep / 4), 2)
        for i in 0...steps {
            let deg = start + sweep * CGFloat(i) / CGFloat(steps)
            let rad = deg * .pi / 180
            let p = CGPoint(x: cx + r * cos(rad), y: cy + r * sin(rad))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    static func wheel(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ angleDegrees: CGFloat) {
        circle(&ctx, cx, cy, 12, tireBlack)
        circle(&ctx, cx, cy, 8.2, rimGrey)
        circle(&ctx, cx, cy, 7.2, Color(hex: 0x0E1013))
        let base = angleDegrees * .pi / 180
        for i in 0..<8 {
            let a = base + 2 * .pi * CGFloat(i) / 8
            line(&ctx, CGPoint(x: cx, y: cy), CGPoint(x: cx + 7.4 * cos(a), y: cy + 7.4 * sin(a)), rimGrey, 0.9)
        }
        circle(&ctx, cx + 9.8 * cos(base), cy + 9.8 * sin(base), 1.1, bodyOrange)
        circle(&ctx, cx, cy, 1.6, chrome)
    }

    static func draw(_ context: inout GraphicsContext, size: CGSize, progress: CGFloat) {
        drawStars(&context, size: size, progress: progress)

        let w = size.width
        let h = size.height
        let bikeWidth = w * 0.64
        let u = bikeWidth / 100
        let roadY = h * 0.60

        let startLeft = w
        let endLeft = -bikeWidth
        let left = startLeft + (endLeft - startLeft) * progress
        let distance = startLeft - left
        let top = roadY - 54 * u
        let bob = sin(distance * 0.045) * 0.45

        // Straße.
        var road = Path()
        road.move(to: CGPoint(x: 0, y: roadY))
        road.addLine(to: CGPoint(x: w, y: roadY))
        context.stroke(
            road,
            with: .linearGradient(
                Gradient(colors: [.clear, AppColor.cyan.opacity(0.55), AppColor.volt.opacity(0.55), .clear]),
                startPoint: CGPoint(x: 0, y: roadY),
                endPoint: CGPoint(x: w, y: roadY)
            ),
            lineWidth: 2
        )

        // Laufende Straßenmarkierungen.
        let dashPeriod = w / 4
        let dashLength = dashPeriod * 0.28
        let total = dashPeriod * 5
        for k in 0...4 {
            var x = (CGFloat(k) * dashPeriod - distance * 0.95).truncatingRemainder(dividingBy: total)
            if x < 0 { x += total }
            x -= dashPeriod
            line(&context, CGPoint(x: x, y: roadY + 16), CGPoint(x: x + dashLength, y: roadY + 16), Color.white.opacity(0.16), 2)
        }

        // Fahrtwind-Streifen.
        for k in 0..<6 {
            let speed = 1.15 + CGFloat(k) * 0.18
            let period = w * 1.4
            var x = (CGFloat(k) * 0.37 * period - distance * speed).truncatingRemainder(dividingBy: period)
            if x < 0 { x += period }
            x -= w * 0.2
            let y = roadY - (10 + CGFloat(k) * 7) * u
            line(&context, CGPoint(x: x, y: y), CGPoint(x: x + (18 + CGFloat(k) * 4) * u, y: y), Color.white.opacity(0.10), 1.5)
        }

        // Weicher Marken-Lichtschein auf der Straße, folgt dem Moped.
        let glowCenter = CGPoint(x: left + 48 * u, y: roadY)
        let glowRadius = 70 * u
        context.fill(
            Path(ellipseIn: CGRect(x: glowCenter.x - glowRadius, y: glowCenter.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2)),
            with: .radialGradient(
                Gradient(colors: [AppColor.cyan.opacity(0.18), .clear]),
                center: glowCenter,
                startRadius: 0,
                endRadius: glowRadius
            )
        )

        // Schatten.
        context.fill(
            Path(ellipseIn: CGRect(x: left + 8 * u, y: roadY - 2 * u, width: 88 * u, height: 5 * u)),
            with: .color(Color.black.opacity(0.45))
        )

        // Auspuff-Wölkchen hinter dem Moped.
        let tipX = left + 99 * u
        let tipY = top + 40 * u
        for i in 0..<6 {
            let t = CGFloat(i) / 5
            let r = (1.6 + CGFloat(i) * 1.6) * u
            let c = CGPoint(x: tipX + CGFloat(i + 1) * 3.4 * u, y: tipY - CGFloat(i) * 1.1 * u)
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                with: .color(Color(hex: 0xB8BEC8).opacity(0.30 * (1 - t)))
            )
        }

        let wheelDegrees = -(distance / (12 * u)) * (180 / .pi)

        context.drawLayer { layer in
            layer.translateBy(x: left, y: top + bob * u)
            layer.scaleBy(x: u, y: u)
            drawBike(&layer, wheelDegrees: wheelDegrees)
        }
    }

    private static func drawBike(_ c: inout GraphicsContext, wheelDegrees: CGFloat) {
        // Scheinwerferkegel nach vorn (links).
        var beam = Path()
        beam.move(to: CGPoint(x: 12, y: 17.5))
        beam.addLine(to: CGPoint(x: -42, y: 6))
        beam.addLine(to: CGPoint(x: -42, y: 30))
        beam.closeSubpath()
        c.fill(
            beam,
            with: .linearGradient(
                Gradient(colors: [.clear, headlight.opacity(0.32)]),
                startPoint: CGPoint(x: -42, y: 17),
                endPoint: CGPoint(x: 12, y: 17)
            )
        )

        // Schwinge / Rahmen.
        line(&c, CGPoint(x: 50, y: 37), CGPoint(x: 84, y: 42), bodyOrangeDark, 3)
        line(&c, CGPoint(x: 21, y: 16), CGPoint(x: 30, y: 25), bodyOrangeDark, 3)

        // Motor mit Zylinderrippen.
        rrect(&c, 46, 34, 20, 12, 3, engineGrey)
        rrect(&c, 48, 28.5, 14, 3, 1.5, engineGrey)
        for i in 0...3 {
            let x = 50 + CGFloat(i) * 3.5
            line(&c, CGPoint(x: x, y: 30), CGPoint(x: x, y: 34), Color(hex: 0x6A717D), 1.6)
        }
        circle(&c, 54, 48, 2.2, chrome)
        line(&c, CGPoint(x: 54, y: 48), CGPoint(x: 48, y: 51.5), chrome, 1.2)

        // Auspuff.
        line(&c, CGPoint(x: 62, y: 43), CGPoint(x: 78, y: 40.5), chrome, 2.2)
        rrect(&c, 76, 37.5, 23, 5, 2.5, chrome)
        circle(&c, 98.5, 40, 1.6, Color(hex: 0x4B4F57))

        // Räder.
        wheel(&c, 14, 42, wheelDegrees)
        wheel(&c, 84, 42, wheelDegrees)

        // Kotflügel.
        arc(&c, 14, 42, 14.8, 205, 130, bodyOrange, 2.2)
        arc(&c, 84, 42, 14.8, 200, 140, bodyOrange, 2.2)

        // Tank / Karosserie, Sitzbank, Heck.
        rrect(&c, 26, 20, 28, 17, 7, bodyOrange)
        rrect(&c, 29, 22, 20, 2.2, 1.1, Color.white.opacity(0.25))
        rrect(&c, 50, 22.5, 38, 7, 3.5, bodyOrange)
        rrect(&c, 50, 17.5, 32, 5.5, 2.7, seatBlack)
        circle(&c, 88.5, 25, 4.5, tailLight.opacity(0.28))
        circle(&c, 88.5, 25, 1.6, tailLight)

        // Gabel, Lenker, Scheinwerfer.
        line(&c, CGPoint(x: 14, y: 42), CGPoint(x: 21, y: 16), chrome, 2.2)
        line(&c, CGPoint(x: 19, y: 14), CGPoint(x: 27, y: 11), Color(hex: 0x2A2C31), 2.4)
        line(&c, CGPoint(x: 26, y: 11), CGPoint(x: 30, y: 10.2), Color.black, 3)
        circle(&c, 15.5, 17.5, 15, headlight.opacity(0.12))
        circle(&c, 15.5, 17.5, 9, headlight.opacity(0.25))
        circle(&c, 15.5, 17.5, 5, chrome)
        circle(&c, 14.6, 17.5, 3.6, headlight)
    }
}
