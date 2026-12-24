import SwiftUI

/// Zeichnet die Profil-Animationen in eine Leinwand. `size` ist der Durchmesser des Profilbilds, `center` dessen Mitte.
/// Rechnungen bewusst in kleinen Schritten mit festen Typen: Als ein Ausdruck prüft Swift sie zu langsam.
struct AvatarEffectPainter {
    let context: GraphicsContext
    let center: CGPoint
    let size: CGFloat
    let time: CGFloat

    private static let full: CGFloat = .pi * 2

    func draw(_ effect: AvatarEffect) {
        switch effect {
        case .glow: glow()
        case .orbit: orbit()
        case .sparks: sparks()
        case .speed: speed()
        case .polar: polar()
        case .confetti: confetti()
        case .comet: comet()
        case .tacho: tacho()
        case .lightning: lightning()
        case .stardust: stardust()
        case .snow: snow()
        case .hearts: hearts()
        case .pulse: radar()
        case .newyear2627: break // eigene Ansicht: NewYearAvatarEffect
        }
    }

    // MARK: Bausteine

    private func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    /// Feste „Zufallszahl“ 0…1 je Index, damit Teilchen nicht bei jedem Bild springen.
    private func random(_ index: Int) -> CGFloat {
        let value: CGFloat = sin(CGFloat(index) * 12.9898 + 4.1414) * 43758.5453
        return value - floor(value)
    }

    private func fraction(_ value: CGFloat) -> CGFloat { value - floor(value) }

    private func circle(_ at: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2))
    }

    private func arc(_ radius: CGFloat, from: CGFloat, to: CGFloat) -> Path {
        Path { path in
            path.addArc(center: center, radius: radius, startAngle: .radians(Double(from)), endAngle: .radians(Double(to)), clockwise: false)
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { path in path.move(to: a); path.addLine(to: b) }
    }

    private func dot(_ at: CGPoint, radius: CGFloat, color: Color, opacity: CGFloat = 1) {
        context.fill(circle(at, radius * 2.4), with: .color(color.opacity(Double(opacity) * 0.22)))
        context.fill(circle(at, radius), with: .color(color.opacity(Double(opacity))))
    }

    /// Bogen, der nach hinten dünner und durchsichtiger wird. `direction` 1 = im Uhrzeigersinn.
    private func tail(radius: CGFloat, head: CGFloat, length: CGFloat, width: CGFloat, color: Color, direction: CGFloat = 1) {
        let steps = 12
        for step in 0..<steps {
            let near: CGFloat = head - direction * length * CGFloat(step) / CGFloat(steps)
            let far: CGFloat = head - direction * length * CGFloat(step + 1) / CGFloat(steps)
            let strength: CGFloat = 1 - CGFloat(step) / CGFloat(steps)
            let style = StrokeStyle(lineWidth: max(1, width * strength), lineCap: .round)
            context.stroke(arc(radius, from: min(near, far), to: max(near, far)), with: .color(color.opacity(Double(strength))), style: style)
        }
    }

    private func star(_ at: CGPoint, _ r: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: at.x, y: at.y - r))
            path.addQuadCurve(to: CGPoint(x: at.x + r, y: at.y), control: at)
            path.addQuadCurve(to: CGPoint(x: at.x, y: at.y + r), control: at)
            path.addQuadCurve(to: CGPoint(x: at.x - r, y: at.y), control: at)
            path.addQuadCurve(to: CGPoint(x: at.x, y: at.y - r), control: at)
        }
    }

    private func heart(_ at: CGPoint, _ r: CGFloat) -> Path {
        Path { path in
            let bottom = CGPoint(x: at.x, y: at.y + r)
            let top = CGPoint(x: at.x, y: at.y - r * 0.35)
            path.move(to: bottom)
            path.addCurve(to: top, control1: CGPoint(x: at.x - r * 1.7, y: at.y - r * 0.15), control2: CGPoint(x: at.x - r * 0.75, y: at.y - r * 1.35))
            path.addCurve(to: bottom, control1: CGPoint(x: at.x + r * 0.75, y: at.y - r * 1.35), control2: CGPoint(x: at.x + r * 1.7, y: at.y - r * 0.15))
        }
    }

    /// Weicher Schein. Echte Weichzeichnung kostet bei jedem Bild viel Rechenzeit; an kleinen Profilbildern sind es nur
    /// 1 bis 4 Punkt, dort sehen drei übereinanderliegende, verschieden breite Striche fast gleich aus.
    private func softStroke(_ path: Path, with shading: GraphicsContext.Shading, lineWidth: CGFloat, blur: CGFloat, opacity: Double = 1) {
        var layer = context
        guard size <= 60 else {
            layer.opacity = opacity
            layer.addFilter(.blur(radius: blur))
            layer.stroke(path, with: shading, lineWidth: lineWidth)
            return
        }
        layer.opacity = opacity * 0.35
        let widths: [CGFloat] = [lineWidth + blur * 2, lineWidth, max(1, lineWidth - blur * 2)]
        for width in widths { layer.stroke(path, with: shading, lineWidth: width) }
    }

    /// Ring mit Farbverlauf rundherum, der sich dreht.
    private func ring(radius: CGFloat, width: CGFloat, colors: [Color], degrees: CGFloat, blur: CGFloat = 0, opacity: Double = 1) {
        let shading = GraphicsContext.Shading.conicGradient(Gradient(colors: colors), center: center, angle: .degrees(Double(degrees)))
        if blur > 0 {
            softStroke(circle(center, radius), with: shading, lineWidth: max(1.5, width), blur: blur, opacity: opacity)
            return
        }
        var layer = context
        layer.opacity = opacity
        layer.stroke(circle(center, radius), with: shading, lineWidth: max(1.5, width))
    }

    // MARK: Überarbeitete Animationen

    private func glow() {
        let colors: [Color] = [AppColor.accent, .purple, .pink, .orange, AppColor.accent]
        let breathe: CGFloat = 0.5 + 0.5 * sin(time * 2.2)
        ring(radius: size * 0.57, width: size * (0.13 + 0.05 * breathe), colors: colors, degrees: time * 80, blur: size * 0.06, opacity: 0.8)
        ring(radius: size * 0.555, width: size * 0.05, colors: colors, degrees: time * 80)
        ring(radius: size * 0.525, width: size * 0.012, colors: [.white, .clear, .white.opacity(0.8), .clear, .white], degrees: -time * 140)
    }

    private func orbit() {
        context.stroke(circle(center, size * 0.6), with: .color(.white.opacity(0.14)), lineWidth: 1)
        for index in 0..<3 {
            let angle: CGFloat = time * 2 + CGFloat(index) * Self.full / 3
            let color: Color = index == 1 ? .white : AppColor.accent
            tail(radius: size * 0.6, head: angle, length: 1.1, width: size * 0.07, color: color)
            dot(point(size * 0.6, angle), radius: size * 0.052, color: color)
        }
        let moon: CGFloat = -time * 1.3
        dot(point(size * 0.72, moon), radius: size * 0.028, color: .white, opacity: 0.8)
    }

    private func sparks() {
        let colors: [Color] = [.yellow, .orange, .white]
        ring(radius: size * 0.54, width: size * 0.03, colors: [.orange, .yellow, .red.opacity(0.7), .orange], degrees: time * 50, opacity: 0.85)
        for index in 0..<16 {
            let speed: CGFloat = 0.45 + random(index) * 0.5
            let phase: CGFloat = fraction(time * speed + random(index + 40))
            let angle: CGFloat = random(index + 80) * Self.full + time * 0.25
            let at = point(size * (0.52 + phase * 0.3), angle)
            let fade = Double(1 - phase)
            let color = colors[index % colors.count]
            if index % 2 == 0 {
                context.fill(star(at, size * 0.09 * (1 - phase * 0.5)), with: .color(color.opacity(fade)))
            } else {
                dot(at, radius: size * 0.018, color: color, opacity: 1 - phase)
            }
        }
    }

    private func speed() {
        for index in 0..<3 {
            let turn: CGFloat = time * (4.6 - CGFloat(index) * 0.9) + CGFloat(index) * 2.1
            let color: Color = index == 1 ? .white : AppColor.accent
            tail(radius: size * (0.55 + CGFloat(index) * 0.055), head: turn, length: 2.0, width: size * 0.055, color: color)
        }
        // Fahrtwind: kurze Striche, die von rechts nach links vorbeiziehen (nur außerhalb des Bilds).
        for index in 0..<8 {
            let phase: CGFloat = fraction(time * (0.9 + random(index) * 0.8) + random(index + 7))
            let side: CGFloat = index % 2 == 0 ? -1 : 1
            let y: CGFloat = center.y + side * size * (0.3 + random(index + 3) * 0.42)
            let x: CGFloat = center.x + size * (0.85 - phase * 1.7)
            let start = CGPoint(x: x, y: y)
            guard hypot(start.x - center.x, start.y - center.y) > size * 0.58 else { continue }
            let path = line(start, CGPoint(x: x + size * 0.14, y: y))
            context.stroke(path, with: .color(.white.opacity(Double(sin(phase * .pi)) * 0.7)), style: StrokeStyle(lineWidth: max(1, size * 0.018), lineCap: .round))
        }
    }

    /// Wehende Lichtbänder statt starrer Kreise.
    private func polar() {
        let palettes: [[Color]] = [
            [.clear, .green, .mint, .cyan, .clear, .green.opacity(0.5), .clear],
            [.clear, .cyan, .blue, .purple, .clear, .cyan.opacity(0.4), .clear],
            [.clear, .purple, .pink.opacity(0.8), .clear, .mint, .clear],
        ]
        for index in 0..<3 {
            let path = wave(index)
            let direction: CGFloat = index == 1 ? -1 : 1
            let degrees: CGFloat = time * (36 + CGFloat(index) * 21) * direction + CGFloat(index) * 110
            let shading = GraphicsContext.Shading.conicGradient(Gradient(colors: palettes[index]), center: center, angle: .degrees(Double(degrees)))
            softStroke(path, with: shading, lineWidth: max(3, size * 0.12), blur: size * 0.055)
            context.stroke(path, with: shading, lineWidth: max(1.5, size * 0.028))
        }
        for index in 0..<6 {
            let twinkle: CGFloat = max(0, sin(time * 1.7 + random(index) * 9))
            let at = point(size * (0.62 + random(index + 11) * 0.16), random(index + 5) * Self.full)
            context.fill(star(at, size * 0.045 * twinkle), with: .color(.white.opacity(Double(twinkle))))
        }
    }

    private func wave(_ index: Int) -> Path {
        let steps = 48
        let base: CGFloat = size * (0.55 + CGFloat(index) * 0.035)
        let waves = CGFloat(3 + index)
        let shift: CGFloat = time * (1.1 + CGFloat(index) * 0.45)
        return Path { path in
            for step in 0...steps {
                let angle: CGFloat = CGFloat(step) / CGFloat(steps) * Self.full
                let swell: CGFloat = sin(angle * waves + shift) * 0.03 + sin(angle * 2 - shift * 0.7) * 0.015
                let at = point(base + size * swell, angle)
                if step == 0 { path.move(to: at) } else { path.addLine(to: at) }
            }
            path.closeSubpath()
        }
    }

    private func confetti() {
        let colors: [Color] = [.yellow, .pink, .cyan, .green, .orange, .purple, .white]
        for index in 0..<24 {
            let fall: CGFloat = 0.28 + random(index) * 0.28
            let phase: CGFloat = fraction(time * fall + random(index + 31))
            let sway: CGFloat = sin(time * 2.4 + random(index + 2) * 8) * size * 0.06
            let x: CGFloat = center.x + (random(index + 17) - 0.5) * size * 1.5 + sway
            let y: CGFloat = center.y + (phase * 1.6 - 0.8) * size
            let flip: CGFloat = cos(time * (4 + random(index + 9) * 4) + CGFloat(index))
            var piece = context
            piece.opacity = Double(min(1, sin(phase * .pi) * 1.8))
            piece.translateBy(x: x, y: y)
            piece.rotate(by: .radians(Double(time * 2 + CGFloat(index))))
            piece.scaleBy(x: 1, y: max(0.15, abs(flip)))
            piece.fill(confettiShape(index), with: .color(colors[index % colors.count]))
        }
    }

    private func confettiShape(_ index: Int) -> Path {
        let w: CGFloat = max(2, size * 0.055)
        if index % 5 == 0 { return Path(ellipseIn: CGRect(x: -w / 2, y: -w / 2, width: w, height: w)) }
        if index % 7 == 0 {
            return Path { path in
                path.move(to: CGPoint(x: 0, y: -w * 0.8))
                path.addLine(to: CGPoint(x: w * 0.7, y: w * 0.5))
                path.addLine(to: CGPoint(x: -w * 0.7, y: w * 0.5))
                path.closeSubpath()
            }
        }
        return Path(roundedRect: CGRect(x: -w / 2, y: -w * 0.85, width: w, height: w * 1.7), cornerRadius: 1)
    }

    // MARK: Neue Animationen

    private func comet() {
        context.stroke(circle(center, size * 0.56), with: .color(.white.opacity(0.1)), lineWidth: 1)
        let head: CGFloat = time * 2.6
        tail(radius: size * 0.58, head: head, length: 3.2, width: size * 0.13, color: .cyan)
        tail(radius: size * 0.58, head: head, length: 1.6, width: size * 0.06, color: .white)
        dot(point(size * 0.58, head), radius: size * 0.07, color: .white)
        for index in 0..<9 {
            let age: CGFloat = fraction(time * 1.3 + random(index))
            let angle: CGFloat = head - 0.3 - age * 2.6
            let drift: CGFloat = (random(index + 20) - 0.5) * size * 0.28 * age
            context.fill(star(point(size * 0.58 + drift, angle), size * 0.04 * (1 - age)), with: .color(.cyan.opacity(Double(1 - age))))
        }
    }

    /// Drehzahlmesser: dreht hoch, schaltet, dreht wieder hoch; im roten Bereich blinkt er.
    private func tacho() {
        let ticks = 30
        let start: CGFloat = .pi * 0.75
        let sweep: CGFloat = .pi * 1.5
        let cycle: CGFloat = fraction(time / 2.2)
        let revs: CGFloat = cycle < 0.8 ? 0.15 + 0.85 * pow(cycle / 0.8, 0.7) : 1 - (cycle - 0.8) * 3.5
        for index in 0..<ticks {
            let part: CGFloat = CGFloat(index) / CGFloat(ticks - 1)
            let angle: CGFloat = start + sweep * part
            let lit = part <= revs
            let color: Color = part > 0.82 ? .red : (part > 0.6 ? .orange : AppColor.accent)
            let outer: CGFloat = size * (lit ? 0.69 : 0.65)
            let path = line(point(size * 0.55, angle), point(outer, angle))
            context.stroke(path, with: .color(lit ? color : Color.white.opacity(0.18)), style: StrokeStyle(lineWidth: max(1.5, size * 0.032), lineCap: .round))
        }
        dot(point(size * 0.62, start + sweep * revs), radius: size * 0.035, color: .white)
        if revs > 0.9 && fraction(time * 8) < 0.5 {
            ring(radius: size * 0.53, width: size * 0.05, colors: [.red, .orange, .red], degrees: 0, blur: size * 0.03)
        }
    }

    private func lightning() {
        ring(radius: size * 0.54, width: size * 0.035, colors: [.cyan, .blue, .white, .blue, .cyan], degrees: time * 190)
        let frame = Int(time * 11)
        for bolt in 0..<4 {
            let seed = frame &* 7 &+ bolt &* 131
            guard random(seed) > 0.3 else { continue }
            let from: CGFloat = random(seed + 1) * Self.full
            let span: CGFloat = 0.6 + random(seed + 2) * 0.8
            let path = boltPath(from: from, span: span, seed: seed)
            softStroke(path, with: .color(.cyan), lineWidth: max(3, size * 0.09), blur: size * 0.04)
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: max(1, size * 0.022), lineCap: .round, lineJoin: .round))
        }
    }

    private func boltPath(from: CGFloat, span: CGFloat, seed: Int) -> Path {
        Path { path in
            for step in 0...6 {
                let angle: CGFloat = from + span * CGFloat(step) / 6
                let jag: CGFloat = (random(seed + step * 3 + 5) - 0.5) * size * 0.2
                let at = point(size * 0.6 + jag, angle)
                if step == 0 { path.move(to: at) } else { path.addLine(to: at) }
            }
        }
    }

    private func stardust() {
        let colors: [Color] = [.white, .purple, .pink, .cyan]
        ring(radius: size * 0.6, width: size * 0.16, colors: [.clear, .purple, .clear, .pink, .clear], degrees: time * 30, blur: size * 0.08, opacity: 0.7)
        for index in 0..<46 {
            let depth: CGFloat = random(index + 3)
            let angle: CGFloat = random(index) * Self.full + time * (0.35 + (1 - depth) * 0.9)
            let radius: CGFloat = size * (0.54 + depth * 0.3)
            let twinkle: CGFloat = 0.55 + 0.45 * sin(time * 3 + CGFloat(index))
            let r: CGFloat = size * (0.008 + random(index + 9) * 0.02)
            context.fill(circle(point(radius, angle), max(0.6, r)), with: .color(colors[index % colors.count].opacity(Double(twinkle))))
        }
    }

    private func snow() {
        ring(radius: size * 0.545, width: size * 0.045, colors: [.white, .cyan.opacity(0.6), .white.opacity(0.3), .cyan, .white], degrees: time * 20)
        for index in 0..<18 {
            let phase: CGFloat = fraction(time * (0.12 + random(index) * 0.16) + random(index + 8))
            let sway: CGFloat = sin(time * 1.3 + CGFloat(index)) * size * 0.07
            let x: CGFloat = center.x + (random(index + 23) - 0.5) * size * 1.5 + sway
            let y: CGFloat = center.y + (phase * 1.6 - 0.8) * size
            let r: CGFloat = size * (0.025 + random(index + 4) * 0.04)
            let spin: CGFloat = time * 0.8 + CGFloat(index)
            flake(CGPoint(x: x, y: y), r: r, spin: spin, opacity: Double(min(1, sin(phase * .pi) * 1.6)))
        }
    }

    private func flake(_ at: CGPoint, r: CGFloat, spin: CGFloat, opacity: Double) {
        for arm in 0..<3 {
            let angle: CGFloat = spin + CGFloat(arm) * .pi / 3
            let a = CGPoint(x: at.x + cos(angle) * r, y: at.y + sin(angle) * r)
            let b = CGPoint(x: at.x - cos(angle) * r, y: at.y - sin(angle) * r)
            context.stroke(line(a, b), with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: max(0.8, r * 0.28), lineCap: .round))
        }
    }

    private func hearts() {
        let colors: [Color] = [.red, .pink, .purple.opacity(0.9)]
        ring(radius: size * 0.545, width: size * 0.035, colors: [.pink, .red, .pink.opacity(0.4), .pink], degrees: time * 40)
        for index in 0..<10 {
            let phase: CGFloat = fraction(time * (0.3 + random(index) * 0.2) + random(index + 12))
            let side: CGFloat = index % 2 == 0 ? -1 : 1
            let wobble: CGFloat = sin(time * 2 + CGFloat(index)) * size * 0.05
            let x: CGFloat = center.x + side * size * (0.48 + random(index + 6) * 0.24) + wobble
            let y: CGFloat = center.y + size * (0.55 - phase * 1.25)
            let r: CGFloat = size * (0.04 + phase * 0.055)
            context.fill(heart(CGPoint(x: x, y: y), r), with: .color(colors[index % colors.count].opacity(Double(sin(phase * .pi)))))
        }
    }

    private func radar() {
        for index in 0..<3 {
            let phase: CGFloat = fraction(time * 0.55 + CGFloat(index) / 3)
            let width: CGFloat = max(1, size * 0.05 * (1 - phase))
            context.stroke(circle(center, size * (0.52 + phase * 0.36)), with: .color(AppColor.accent.opacity(Double(1 - phase))), lineWidth: width)
        }
        let head: CGFloat = time * 2.2
        tail(radius: size * 0.55, head: head, length: 2.4, width: size * 0.09, color: AppColor.accent)
        dot(point(size * 0.55, head), radius: size * 0.04, color: .white)
    }
}
