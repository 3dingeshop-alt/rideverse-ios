import SwiftUI

/// Zeitachse der Start-Animation; alle Phasen als Anteil der Gesamtdauer (0..1).
/// Werte identisch zu Android (`SplashScene.kt`).
enum SplashTimeline {
    static let durationSeconds: Double = 3.2
    static let holdAfterRideSeconds: Double = 0.35

    static let enterEnd: CGFloat = 0.36
    static let exitStart: CGFloat = 0.70
    static let fadeInEnd: CGFloat = 0.07

    static let wordmarkStart: CGFloat = 0.24
    static let letterStagger: CGFloat = 0.024
    static let letterDuration: CGFloat = 0.14
    static let sheenStart: CGFloat = 0.58
    static let sheenEnd: CGFloat = 0.86
    static let taglineStart: CGFloat = 0.44
    static let taglineEnd: CGFloat = 0.60

    /// Kamerafahrt in Bildschirmbreiten: gleichmäßig, zum Ende leicht beschleunigt.
    static func cameraScroll(_ p: CGFloat) -> CGFloat { 2.3 * p + 0.5 * p * p }

    /// Nickbewegung in Grad: taucht beim Abbremsen vorn ein, hebt beim Gasgeben die Front.
    static func pitchDegrees(_ p: CGFloat) -> CGFloat {
        if p < enterEnd {
            return 1.4 * (1 - SplashMath.easeOutCubic(p / enterEnd)) * SplashMath.smoothStep(0, 0.10, p)
        }
        if p < exitStart { return 0 }
        return -3.6 * SplashMath.smoothStep(0, 0.11, p - exitStart)
    }
}

enum SplashMath {
    static func clamp01(_ t: CGFloat) -> CGFloat { min(max(t, 0), 1) }
    static func easeOutCubic(_ t: CGFloat) -> CGFloat { let x = 1 - clamp01(t); return 1 - x * x * x }
    static func easeInCubic(_ t: CGFloat) -> CGFloat { let x = clamp01(t); return x * x * x }
    static func easeInOutSine(_ t: CGFloat) -> CGFloat { 0.5 - 0.5 * cos(.pi * clamp01(t)) }
    static func smoothStep(_ from: CGFloat, _ to: CGFloat, _ value: CGFloat) -> CGFloat {
        let x = clamp01((value - from) / (to - from))
        return x * x * (3 - 2 * x)
    }
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
    static func fract(_ x: CGFloat) -> CGFloat { x - x.rounded(.down) }
}

/// Kleiner, fester Zufallsgenerator: Sterne, Tannen und Häuser stehen bei jedem Start gleich.
struct SplashRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }

    /// Gleichverteilt in 0..<1.
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) & 0xFFFFFF) / CGFloat(0x1000000)
    }
}

/// Feste Maße der Szene für eine Zeichenfläche. `u` ist die Moped-Einheit (Moped ≈ 104 u breit).
struct SplashMetrics {
    let w: CGFloat
    let h: CGFloat
    /// Bezugsmaß, damit die Szene auch im Querformat und auf dem iPad nicht aus dem Bild wächst.
    let base: CGFloat
    let u: CGFloat
    let groundY: CGFloat
    let roadFarY: CGFloat
    let roadNearY: CGFloat
    let wordmarkCenterY: CGFloat

    private let enterFromX: CGFloat
    private let cruiseFromX: CGFloat
    private let cruiseToX: CGFloat
    private let exitToX: CGFloat

    init(size: CGSize) {
        let base = min(size.width, size.height * 0.62)
        let u = base * 0.66 / 104
        let groundY = size.height * 0.780
        w = size.width
        h = size.height
        self.base = base
        self.u = u
        self.groundY = groundY
        roadFarY = groundY - 7 * u
        roadNearY = groundY + 14 * u
        wordmarkCenterY = size.height * 0.310
        enterFromX = size.width + 60 * u
        cruiseFromX = size.width * 0.54
        cruiseToX = size.width * 0.47
        exitToX = -80 * u
    }

    /// Bildschirm-x der Moped-Mitte.
    func mopedCenterX(_ p: CGFloat) -> CGFloat {
        if p < SplashTimeline.enterEnd {
            return SplashMath.lerp(enterFromX, cruiseFromX, SplashMath.easeOutCubic(p / SplashTimeline.enterEnd))
        }
        if p < SplashTimeline.exitStart {
            let t = (p - SplashTimeline.enterEnd) / (SplashTimeline.exitStart - SplashTimeline.enterEnd)
            return SplashMath.lerp(cruiseFromX, cruiseToX, SplashMath.easeInOutSine(t))
        }
        let t = (p - SplashTimeline.exitStart) / (1 - SplashTimeline.exitStart)
        return SplashMath.lerp(cruiseToX, exitToX, SplashMath.easeInCubic(t))
    }

    func cameraScrollPx(_ p: CGFloat) -> CGFloat { SplashTimeline.cameraScroll(p) * w }

    /// Tatsächlich auf der Straße zurückgelegte Strecke (Kamerafahrt + Bewegung im Bild).
    func groundDistance(_ p: CGFloat) -> CGFloat { cameraScrollPx(p) + (enterFromX - mopedCenterX(p)) }

    /// Geschwindigkeit über Grund, normiert auf 0 (Reisetempo) .. 1 (volle Beschleunigung).
    func speed(_ p: CGFloat) -> CGFloat {
        let a = max(p - 0.008, 0)
        let b = min(p + 0.008, 1)
        let widthsPerUnit = (groundDistance(b) - groundDistance(a)) / (b - a) / w
        return SplashMath.clamp01((widthsPerUnit - 2.6) / 6)
    }
}

/// Zustand des Mopeds für ein Bild.
struct SplashMopedPose {
    let centerX: CGFloat
    let distance: CGFloat
    let speed: CGFloat
    let pitchDegrees: CGFloat
    let time: CGFloat
}

/// Zeichnet die Start-Szene. Statische Geometrie (Pfade, Sterne) wird einmal je Flächengröße gebaut,
/// pro Bild wird nur gezeichnet.
final class SplashRenderer {
    private var cachedSize: CGSize = .zero
    private var metrics: SplashMetrics?
    private var backdrop: SplashBackdrop?
    private let moped = SplashMoped()

    func draw(_ context: GraphicsContext, size: CGSize, progress: CGFloat, tagline: String) {
        guard size.width > 0, size.height > 0 else { return }
        if size != cachedSize || metrics == nil || backdrop == nil {
            let fresh = SplashMetrics(size: size)
            metrics = fresh
            backdrop = SplashBackdrop(metrics: fresh)
            cachedSize = size
        }
        guard let m = metrics, let backdrop else { return }

        let p = SplashMath.clamp01(progress)
        let time = p * CGFloat(SplashTimeline.durationSeconds)
        let scroll = m.cameraScrollPx(p)
        let pose = SplashMopedPose(
            centerX: m.mopedCenterX(p),
            distance: m.groundDistance(p),
            speed: m.speed(p),
            pitchDegrees: SplashTimeline.pitchDegrees(p),
            time: time
        )

        backdrop.drawSky(context, time: time, p: p)
        backdrop.drawLandscape(context, scroll: scroll)
        backdrop.drawRoad(context, scroll: scroll, mopedX: pose.centerX)
        moped.drawRide(context, metrics: m, pose: pose)
        backdrop.drawForeground(context, scroll: scroll)
        SplashWordmark.draw(context, metrics: m, p: p, tagline: tagline)

        let full = Path(CGRect(origin: .zero, size: size))
        context.fill(
            full,
            with: .radialGradient(
                Gradient(colors: [.clear, .clear, Color.black.opacity(0.42)]),
                center: CGPoint(x: m.w / 2, y: m.h * 0.52),
                startRadius: 0,
                endRadius: hypot(m.w, m.h) * 0.62
            )
        )
        let fadeIn = 1 - SplashMath.smoothStep(0, SplashTimeline.fadeInEnd, p)
        if fadeIn > 0 { context.fill(full, with: .color(SplashPalette.background.opacity(fadeIn))) }
    }
}

/// Kleine Zeichenhilfen, damit der Szenencode lesbar bleibt.
extension GraphicsContext {
    func splashLine(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: Color, _ width: CGFloat, cap: CGLineCap = .round) {
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addLine(to: CGPoint(x: x2, y: y2))
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap))
    }

    func splashCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ shading: GraphicsContext.Shading) {
        fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: shading)
    }

    func splashCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: Color) {
        splashCircle(cx, cy, r, .color(color))
    }

    func splashRing(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ shading: GraphicsContext.Shading, _ width: CGFloat) {
        stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: shading, lineWidth: width)
    }

    func splashRoundRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ shading: GraphicsContext.Shading) {
        fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: shading)
    }

    func splashRoundRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
        splashRoundRect(x, y, w, h, r, .color(color))
    }

    /// Kreisbogen als Linienzug; Winkel in Grad, 0 = 3 Uhr, positive Richtung = im Uhrzeigersinn (wie Android).
    func splashArc(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ start: CGFloat, _ sweep: CGFloat, _ color: Color, _ width: CGFloat) {
        var path = Path()
        let steps = max(Int(sweep / 4), 2)
        for i in 0...steps {
            let rad = (start + sweep * CGFloat(i) / CGFloat(steps)) * .pi / 180
            let point = CGPoint(x: cx + r * cos(rad), y: cy + r * sin(rad))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// Kopie dieses Kontexts, um `pivot` gedreht (Grad, im Uhrzeigersinn).
    func splashRotated(_ degrees: CGFloat, around pivot: CGPoint) -> GraphicsContext {
        var copy = self
        copy.translateBy(x: pivot.x, y: pivot.y)
        copy.rotate(by: .degrees(Double(degrees)))
        copy.translateBy(x: -pivot.x, y: -pivot.y)
        return copy
    }
}
