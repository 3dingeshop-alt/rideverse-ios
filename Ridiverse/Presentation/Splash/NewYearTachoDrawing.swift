import SwiftUI

/// Zeichnet den Jahreswechsel-Tacho: Skala mit den Monaten 1–12, Nadel und mechanisches Zählwerk 2026 → 2027.
/// Alles hängt nur von `time` (Sekunden seit Beginn) ab.
struct NewYearTachoDrawing {
    let center: CGPoint
    let radius: CGFloat
    let time: Double

    /// Ab hier dreht die letzte Walze von 6 auf 7.
    static let rollStart: Double = 1.75
    static let rollDuration: Double = 0.55

    func draw(in context: GraphicsContext) {
        drawGlow(context)
        drawSparks(context)
        drawDial(context)
        drawScale(context)
        drawNeedle(context)
        drawOdometer(context)
    }

    // MARK: Gehäuse

    private func circle(_ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }

    private func drawGlow(_ context: GraphicsContext) {
        let reach = radius * 2.2
        // Scheinwerferlicht hinter dem Tacho; wird beim Umspringen kurz heller.
        let snap: Double = Self.rollStart + Self.rollDuration
        let offset: Double = abs(time - snap) / 0.45
        let flash: Double = max(0, 1 - offset)
        let gradient = Gradient(colors: [AppColor.orange.opacity(0.16 + 0.16 * flash), AppColor.orange.opacity(0)])
        context.fill(circle(reach), with: .radialGradient(gradient, center: center, startRadius: radius * 0.6, endRadius: reach))
    }

    private func drawDial(_ context: GraphicsContext) {
        context.fill(circle(radius), with: .color(.black))
        context.fill(circle(radius), with: .color(AppColor.onGold.opacity(0.55)))
        let chrome = Gradient(colors: [AppColor.onMedia, AppColor.onMedia.opacity(0.2), AppColor.onMedia.opacity(0.75), AppColor.onMedia.opacity(0.3)])
        context.stroke(circle(radius), with: .linearGradient(chrome,
                                                            startPoint: CGPoint(x: center.x - radius, y: center.y - radius),
                                                            endPoint: CGPoint(x: center.x + radius, y: center.y + radius)),
                       lineWidth: radius * 0.075)
        context.stroke(circle(radius * 0.93), with: .color(AppColor.gold.opacity(0.35)), lineWidth: 1)
    }

    // MARK: Skala

    /// Winkel in Grad (0 = rechts, 90 = unten): 1 liegt unten links, 12 unten rechts.
    private func angle(month: Double) -> Double { 140 + (month - 1) * 260 / 11 }

    private func point(angle: Double, distance: CGFloat) -> CGPoint {
        let radians = angle * Double.pi / 180
        return CGPoint(x: center.x + CGFloat(cos(radians)) * distance, y: center.y + CGFloat(sin(radians)) * distance)
    }

    private func drawScale(_ context: GraphicsContext) {
        for step in 0...44 {
            let major = step % 4 == 0
            let month = 1 + Double(step) / 4
            var tick = Path()
            tick.move(to: point(angle: angle(month: month), distance: radius * (major ? 0.80 : 0.85)))
            tick.addLine(to: point(angle: angle(month: month), distance: radius * 0.90))
            let color: Color = month >= 12 ? AppColor.signal : AppColor.onMedia.opacity(major ? 0.9 : 0.4)
            context.stroke(tick, with: .color(color), lineWidth: major ? radius * 0.018 : 1)
        }
        for month in 1...12 {
            let label = Text("\(month)")
                .font(.system(size: radius * 0.11, weight: .bold, design: .rounded))
                .foregroundColor(month == 12 ? AppColor.signal : AppColor.gold)
            context.draw(label, at: point(angle: angle(month: Double(month)), distance: radius * 0.68))
        }
        let caption = Text(featureText("MONAT", "MONTH"))
            .font(.system(size: radius * 0.075, weight: .semibold))
            .kerning(radius * 0.02)
            .foregroundColor(AppColor.onMedia.opacity(0.55))
        context.draw(caption, at: CGPoint(x: center.x, y: center.y - radius * 0.32))
    }

    // MARK: Nadel

    /// Dreht durch das Jahr bis 12 und fällt nach dem Umspringen mit kurzem Nachfedern auf 1 zurück.
    private var needleMonth: Double {
        let riseStart = 0.3
        let fallStart = Self.rollStart + Self.rollDuration
        if time < riseStart { return 1 }
        if time < Self.rollStart {
            let p: Double = (time - riseStart) / (Self.rollStart - riseStart)
            let eased: Double = p * p * (3 - 2 * p)
            return 1 + 11 * eased
        }
        if time < fallStart {
            let shake: Double = sin(time * 55)
            return 12 + shake * 0.07
        }
        let after: Double = time - fallStart
        let damping: Double = exp(-6 * after)
        let swing: Double = cos(9 * after)
        return 1 + 11 * damping * swing
    }

    private func drawNeedle(_ context: GraphicsContext) {
        let direction = angle(month: needleMonth)
        var needle = Path()
        needle.move(to: point(angle: direction + 180, distance: radius * 0.14))
        needle.addLine(to: point(angle: direction, distance: radius * 0.80))
        context.stroke(needle, with: .color(AppColor.signal), style: StrokeStyle(lineWidth: radius * 0.032, lineCap: .round))
        context.fill(circle(radius * 0.085), with: .color(AppColor.onMedia.opacity(0.9)))
        context.fill(circle(radius * 0.04), with: .color(.black))
    }

    // MARK: Zählwerk

    /// Walzenweg 0…1 mit leichtem Überschwingen, wie ein einrastendes Zahnrad.
    private var roll: CGFloat {
        let progress: Double = (time - Self.rollStart) / Self.rollDuration
        let q: Double = min(1, max(0, progress)) - 1
        let square: Double = q * q
        let value: Double = 1 + square * (2.4 * q + 1.4)
        return CGFloat(value)
    }

    private func drawOdometer(_ context: GraphicsContext) {
        let width = radius * 0.19
        let height = radius * 0.28
        let gap = radius * 0.015
        let left = center.x - (width * 4 + gap * 3) / 2
        let top = center.y + radius * 0.30
        let digits = ["2", "0", "2"]
        for index in 0..<4 {
            let cell = CGRect(x: left + CGFloat(index) * (width + gap), y: top, width: width, height: height)
            let shape = Path(roundedRect: cell, cornerRadius: radius * 0.02)
            let last = index == 3
            var drum = context
            drum.clip(to: shape)
            drum.fill(shape, with: .color(last ? AppColor.signal : .black))
            if last {
                drawDigit("6", in: drum, x: cell.midX, y: cell.midY - roll * height, size: height)
                drawDigit("7", in: drum, x: cell.midX, y: cell.midY + (1 - roll) * height, size: height)
            } else {
                drawDigit(digits[index], in: drum, x: cell.midX, y: cell.midY, size: height)
            }
            // Wölbung der Walze: oben und unten abgeschattet.
            let shade = Gradient(colors: [Color.black.opacity(0.75), Color.black.opacity(0), Color.black.opacity(0), Color.black.opacity(0.75)])
            drum.fill(shape, with: .linearGradient(shade, startPoint: CGPoint(x: cell.midX, y: cell.minY), endPoint: CGPoint(x: cell.midX, y: cell.maxY)))
            context.stroke(shape, with: .color(AppColor.onMedia.opacity(0.35)), lineWidth: 1)
        }
    }

    private func drawDigit(_ digit: String, in context: GraphicsContext, x: CGFloat, y: CGFloat, size: CGFloat) {
        let text = Text(digit)
            .font(.system(size: size * 0.72, weight: .heavy, design: .rounded))
            .foregroundColor(AppColor.onMedia)
        context.draw(text, at: CGPoint(x: x, y: y))
    }

    // MARK: Funken

    /// Ein einzelner Funkenschlag, wenn die Walze einrastet; feste Winkel statt Zufall.
    private func drawSparks(_ context: GraphicsContext) {
        let sparkStart: Double = Self.rollStart + Self.rollDuration - 0.1
        let p: Double = time - sparkStart
        guard p > 0, p < 1 else { return }
        let rest: Double = 1 - p
        let travel: Double = 1 - rest * rest
        for index in 0..<28 {
            let direction = Double(index) * 137.5
            let spread: Double = 0.25 + Double(index % 5) * 0.11
            let factor: Double = 1.08 + travel * spread
            let fall: Double = 0.22 * p * p
            let reach: CGFloat = radius * CGFloat(factor)
            let length: CGFloat = radius * CGFloat(0.16 * rest)
            let drop: CGFloat = radius * CGFloat(fall)
            let start = point(angle: direction, distance: reach)
            let end = point(angle: direction, distance: reach + length)
            var spark = Path()
            spark.move(to: CGPoint(x: start.x, y: start.y + drop))
            spark.addLine(to: CGPoint(x: end.x, y: end.y + drop))
            let colors: [Color] = [AppColor.onMedia, AppColor.gold, AppColor.orange]
            let color: Color = colors[index % 3]
            context.stroke(spark, with: .color(color.opacity(1 - p)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
