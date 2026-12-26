import SwiftUI

/// Farben der Kaffee-Illustration (ein Bild, kein UI – wie `SplashPalette`).
enum CoffeePalette {
    static let dark = Color(hex: 0x2A1209)
    static let brown = Color(hex: 0x6B3517)
    static let crema = Color(hex: 0xE0A862)
    static let bean = Color(hex: 0x8A4B22)
    static let beanLight = Color(hex: 0xC07A3C)
    static let glow = Color(hex: 0xFF9A3D)
    static let glass = Color(hex: 0xEAF2FF)
    static let needle = Color(hex: 0xFF4A3D)
}

/// Glastasse mit Tankanzeige. Gezeichnet im Raster 100 × 100 um die Mitte; `fill` 0…1 ist der Füllstand.
struct CoffeeMugDrawing {
    var fill: CGFloat
    var time: CGFloat = 0
    /// Stärke der Wellen auf dem Kaffee (0 = ruhig).
    var wave: CGFloat = 0
    /// Glas auf hellem Grund braucht dunklere Kanten.
    var edge: Color = CoffeePalette.glass

    static let rimY: CGFloat = -46
    static let floorY: CGFloat = 40
    /// Oberkante des Kaffees im Raster.
    static func surfaceY(_ fill: CGFloat) -> CGFloat { SplashMath.lerp(floorY, rimY + 9, SplashMath.clamp01(fill)) }

    private func cup(inset i: CGFloat) -> Path {
        let left = -38 + i, right = 38 - i, top = Self.rimY, bottom = 46 - i
        let radius: CGFloat = 17 - i * 0.6
        var path = Path()
        path.move(to: CGPoint(x: left - 2, y: top))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: bottom), control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: right - radius, y: bottom))
        path.addQuadCurve(to: CGPoint(x: right, y: bottom - radius), control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: right + 2, y: top))
        path.closeSubpath()
        return path
    }

    private var handle: Path {
        var path = Path()
        path.move(to: CGPoint(x: 38, y: -26))
        path.addCurve(to: CGPoint(x: 38, y: 24), control1: CGPoint(x: 68, y: -30), control2: CGPoint(x: 66, y: 24))
        return path
    }

    func draw(in c: GraphicsContext) {
        c.stroke(handle, with: .color(edge.opacity(0.32)), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        c.stroke(handle, with: .color(edge.opacity(0.75)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        c.fill(cup(inset: 0), with: .color(edge.opacity(0.14)))
        if fill > 0 { drawCoffee(c) }
        c.stroke(cup(inset: 0), with: .color(edge.opacity(0.85)), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        // Lichtkante links.
        c.splashLine(-31, -36, -30, 18, Color.white.opacity(0.45), 3)
        c.splashLine(-30, 25, -29, 28, Color.white.opacity(0.35), 3)
        drawGauge(c)
    }

    private func drawCoffee(_ c: GraphicsContext) {
        let surface = Self.surfaceY(fill)
        var inside = c
        inside.clip(to: cup(inset: 4))
        var body = Path()
        body.move(to: CGPoint(x: -44, y: 50))
        var crema = Path()
        for step in 0...22 {
            let x = -44 + CGFloat(step) * 4
            let y = surface + (sin(x * 0.13 + time * 9) * 1.9 + sin(x * 0.07 - time * 6) * 1.4) * wave
            body.addLine(to: CGPoint(x: x, y: y))
            if step == 0 { crema.move(to: CGPoint(x: x, y: y)) } else { crema.addLine(to: CGPoint(x: x, y: y)) }
        }
        body.addLine(to: CGPoint(x: 44, y: 50))
        body.closeSubpath()
        inside.fill(body, with: .linearGradient(
            Gradient(colors: [CoffeePalette.brown, CoffeePalette.dark]),
            startPoint: CGPoint(x: 0, y: surface), endPoint: CGPoint(x: 0, y: 46)))
        inside.stroke(crema, with: .color(CoffeePalette.crema), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
    }

    /// Tankanzeige auf der Tasse: Die Nadel steigt mit dem Kaffee von leer auf voll.
    private func drawGauge(_ c: GraphicsContext) {
        let center = CGPoint(x: 3, y: 17)
        c.splashCircle(center.x, center.y - 4, 21, Color.black.opacity(0.62))
        c.splashRing(center.x, center.y - 4, 21, .color(Color.white.opacity(0.7)), 1.2)
        c.splashArc(center.x, center.y, 14, 200, 140, Color.white.opacity(0.85), 1.6)
        c.splashArc(center.x, center.y, 14, 200, 26, CoffeePalette.needle, 2.6)
        for i in 0...4 {
            let angle = (200 + CGFloat(i) * 35) * .pi / 180
            c.splashLine(center.x + 11 * cos(angle), center.y + 11 * sin(angle), center.x + 14 * cos(angle), center.y + 14 * sin(angle), Color.white, 1.2)
        }
        let shake = wave * sin(time * 40) * 1.5
        let angle = (200 + 140 * SplashMath.clamp01(fill) + shake) * .pi / 180
        c.splashLine(center.x, center.y, center.x + 12.5 * cos(angle), center.y + 12.5 * sin(angle), CoffeePalette.needle, 2.2)
        c.splashCircle(center.x, center.y, 2.6, Color.white)
    }
}
