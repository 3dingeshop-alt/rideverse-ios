import SwiftUI

/// Fertige Banner-Motive. Sie werden auf dem Gerät zu einem normalen Bild gezeichnet und wie ein eigenes Foto hochgeladen –
/// dadurch sehen sie auch ältere App-Versionen und Android.
enum BannerDesign: String, CaseIterable, Identifiable {
    case palette, sunset, night, neon, aurora, stripes, carbon, road
    case alpine, skyline, lights, flames, finish, forest, retro, topo, warp
    var id: String { rawValue }

    var title: String {
        switch self {
        case .palette: return featureText("Deine Farbwelt", "Your colors")
        case .sunset: return featureText("Abendrunde", "Sunset ride")
        case .night: return featureText("Sternennacht", "Starry night")
        case .neon: return featureText("Neonraster", "Neon grid")
        case .aurora: return featureText("Polarlicht", "Northern lights")
        case .stripes: return featureText("Rennstreifen", "Racing stripes")
        case .carbon: return "Carbon"
        case .road: return featureText("Landstraße", "Country road")
        case .alpine: return featureText("Alpenpass", "Mountain pass")
        case .skyline: return featureText("Nachtstadt", "City night")
        case .lights: return featureText("Lichtspuren", "Light trails")
        case .flames: return featureText("Flammen", "Flames")
        case .finish: return featureText("Zielflagge", "Finish line")
        case .forest: return featureText("Waldweg", "Forest trail")
        case .retro: return "Retro 80"
        case .topo: return featureText("Höhenlinien", "Contours")
        case .warp: return featureText("Vollgas", "Full throttle")
        }
    }

    /// Verlauf von oben nach unten (Motivfarben, unabhängig von der Farbwelt).
    var sky: [Color] {
        switch self {
        case .palette: return [AppColor.accent, AppColor.surface]
        case .sunset: return [Color(hex: 0x1B0B45), Color(hex: 0x8E2A7E), Color(hex: 0xE8486A), Color(hex: 0xFFB347)]
        case .night: return [Color(hex: 0x050816), Color(hex: 0x14264D)]
        case .neon: return [Color(hex: 0x12002B), Color(hex: 0x3A0066)]
        case .aurora: return [Color(hex: 0x02111B), Color(hex: 0x05384A)]
        case .stripes: return [Color(hex: 0x14141A), Color(hex: 0x26262E)]
        case .carbon: return [Color(hex: 0x1C1C1E), Color(hex: 0x08080A)]
        case .road: return [Color(hex: 0x12274A), Color(hex: 0x4F86B5), Color(hex: 0xF3B98A)]
        case .alpine: return [Color(hex: 0x0E2247), Color(hex: 0x3D6FA8), Color(hex: 0xF7C9A0)]
        case .skyline: return [Color(hex: 0x070A1F), Color(hex: 0x23184D), Color(hex: 0x7A2E6B)]
        case .lights: return [Color(hex: 0x03040C), Color(hex: 0x0E1230)]
        case .flames: return [Color(hex: 0x0B0505), Color(hex: 0x2A0A06)]
        case .finish: return [Color(hex: 0x17171C), Color(hex: 0x050507)]
        case .forest: return [Color(hex: 0x0E2A2A), Color(hex: 0x2F6B57), Color(hex: 0xB9D9A8)]
        case .retro: return [Color(hex: 0x1A0533), Color(hex: 0x5B1166), Color(hex: 0xC2306B)]
        case .topo: return [AppColor.pulseDeep, Color(hex: 0x0B0D12)]
        case .warp: return [Color(hex: 0x05060F), Color(hex: 0x101A3D)]
        }
    }
}

/// Zeichnet ein Motiv in beliebiger Größe (Vorschau und Upload verwenden dieselbe Ansicht).
struct BannerArtwork: View {
    let design: BannerDesign
    var slogan: String = ""

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(colors: design.sky, startPoint: .top, endPoint: .bottom)
                Canvas { context, size in draw(context, size) }
                // Sanfte Abdunklung am Rand gibt Tiefe und hält den Schriftzug lesbar.
                RadialGradient(colors: [.clear, Color.black.opacity(0.42)], center: .center,
                               startRadius: proxy.size.height * 0.35, endRadius: proxy.size.width * 0.68)
                let text = slogan.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: proxy.size.height * 0.16, weight: .black, design: .rounded))
                        .italic()
                        .foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .shadow(color: .black.opacity(0.6), radius: proxy.size.height * 0.03, y: 2)
                        .padding(.horizontal, proxy.size.width * 0.06)
                }
            }
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        switch design {
        case .palette: paletteMotif(context, size)
        case .sunset: sunset(context, size)
        case .night: night(context, size)
        case .neon: neon(context, size)
        case .aurora: aurora(context, size)
        case .stripes: stripes(context, size)
        case .carbon: carbon(context, size)
        case .road: road(context, size)
        case .alpine: alpine(context, size)
        case .skyline: skyline(context, size)
        case .lights: lights(context, size)
        case .flames: flames(context, size)
        case .finish: finish(context, size)
        case .forest: forest(context, size)
        case .retro: retro(context, size)
        case .topo: topo(context, size)
        case .warp: warp(context, size)
        }
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
        }
    }

    private func scaled(_ size: CGSize, _ points: [(CGFloat, CGFloat)]) -> Path {
        polygon(points.map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) })
    }

    private func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private func random(_ index: Int) -> CGFloat {
        let value: CGFloat = sin(CGFloat(index) * 12.9898 + 4.1414) * 43758.5453
        return value - floor(value)
    }

    private func stars(_ context: GraphicsContext, _ size: CGSize, count: Int) {
        for index in 0..<count {
            let x: CGFloat = random(index) * size.width
            let y: CGFloat = random(index + 100) * size.height * 0.7
            let r: CGFloat = size.height * (0.003 + random(index + 200) * 0.006)
            context.fill(disc(x, y, r), with: .color(.white.opacity(Double(0.35 + random(index + 300) * 0.6))))
        }
    }

    /// Weiches Leuchten um einen Punkt.
    private func glow(_ context: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
        context.fill(disc(x, y, r), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                                          center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
    }

    private func paletteMotif(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.2, size.height * 0.25, size.height * 0.9, AppColor.pulse.opacity(0.75))
        glow(context, size.width * 0.82, size.height * 0.8, size.height * 0.85, AppColor.secondary.opacity(0.65))
        for index in 0..<6 {
            let r: CGFloat = size.height * (0.18 + random(index) * 0.45)
            let path = disc(random(index + 10) * size.width, random(index + 20) * size.height, r)
            context.fill(path, with: .color(.white.opacity(0.07)))
            context.stroke(path, with: .color(.white.opacity(0.14)), lineWidth: 1)
        }
    }

    private func sunset(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.68, size.height * 0.62, size.height * 0.75, Color(hex: 0xFFE08A).opacity(0.55))
        context.fill(disc(size.width * 0.68, size.height * 0.62, size.height * 0.24), with: .color(Color(hex: 0xFFE08A)))
        context.fill(scaled(size, [(0, 0.78), (0.18, 0.55), (0.36, 0.72), (0.52, 0.6), (0.78, 0.82), (1, 0.62), (1, 1), (0, 1)]), with: .color(Color(hex: 0x4A1942).opacity(0.9)))
        context.fill(scaled(size, [(0, 0.86), (0.3, 0.72), (0.55, 0.88), (0.82, 0.74), (1, 0.84), (1, 1), (0, 1)]), with: .color(Color(hex: 0x1A0A24)))
    }

    private func night(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.3, size.height * 0.2, size.height * 0.8, Color(hex: 0x3B4FA8).opacity(0.45))
        stars(context, size, count: 130)
        glow(context, size.width * 0.8, size.height * 0.34, size.height * 0.32, Color(hex: 0xF4F1DE).opacity(0.28))
        context.fill(disc(size.width * 0.8, size.height * 0.34, size.height * 0.12), with: .color(Color(hex: 0xF4F1DE)))
        context.fill(disc(size.width * 0.775, size.height * 0.31, size.height * 0.11), with: .color(Color(hex: 0x0A1230)))
        context.fill(scaled(size, [(0, 0.84), (0.22, 0.62), (0.4, 0.82), (0.66, 0.56), (1, 0.86), (1, 1), (0, 1)]), with: .color(.black.opacity(0.75)))
    }

    private func neon(_ context: GraphicsContext, _ size: CGSize) {
        let horizon: CGFloat = size.height * 0.56
        stars(context, size, count: 40)
        glow(context, size.width * 0.5, horizon, size.height * 0.62, Color(hex: 0xFF2E97).opacity(0.6))
        context.fill(disc(size.width * 0.5, horizon, size.height * 0.26), with: .color(Color(hex: 0xFF2E97)))
        context.fill(Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)), with: .color(Color(hex: 0x0D0020)))
        let grid = Color(hex: 0x00E5FF).opacity(0.75)
        for index in 0..<7 {
            let part: CGFloat = CGFloat(index) / 6
            let y: CGFloat = horizon + (size.height - horizon) * part * part
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(grid), lineWidth: 1)
        }
        for index in -8...8 {
            let top = CGPoint(x: size.width * 0.5 + CGFloat(index) * size.width * 0.045, y: horizon)
            let bottom = CGPoint(x: size.width * 0.5 + CGFloat(index) * size.width * 0.19, y: size.height)
            context.stroke(Path { $0.move(to: top); $0.addLine(to: bottom) }, with: .color(grid), lineWidth: 1)
        }
    }

    private func aurora(_ context: GraphicsContext, _ size: CGSize) {
        stars(context, size, count: 60)
        let colors: [Color] = [.green, .cyan, .purple]
        for band in 0..<3 {
            var layer = context
            layer.addFilter(.blur(radius: size.height * 0.07))
            let path = Path { path in
                for step in 0...40 {
                    let x: CGFloat = CGFloat(step) / 40 * size.width
                    let phase: CGFloat = CGFloat(step) / 40 * 7 + CGFloat(band) * 2
                    let y: CGFloat = size.height * (0.3 + CGFloat(band) * 0.13) + sin(phase) * size.height * 0.13
                    if step == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            layer.stroke(path, with: .color(colors[band].opacity(0.7)), lineWidth: size.height * 0.12)
        }
        context.fill(scaled(size, [(0, 0.88), (0.25, 0.7), (0.45, 0.86), (0.7, 0.66), (1, 0.9), (1, 1), (0, 1)]), with: .color(.black.opacity(0.85)))
    }

    private func stripes(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.6, size.height * 0.5, size.height * 0.95, AppColor.pulse.opacity(0.35))
        let bands: [(CGFloat, CGFloat, Color)] = [(0.5, 0.11, AppColor.accent), (0.64, 0.05, .white), (0.72, 0.025, AppColor.accent.opacity(0.7))]
        for band in bands {
            let start: CGFloat = band.0
            let width: CGFloat = band.1
            context.fill(scaled(size, [(start, 0), (start + width, 0), (start + width - 0.22, 1), (start - 0.22, 1)]), with: .color(band.2))
        }
    }

    private func carbon(_ context: GraphicsContext, _ size: CGSize) {
        let cell: CGFloat = size.height / 18
        guard cell > 0 else { return }
        let columns = Int(size.width / cell) + 1
        for row in 0..<19 {
            for column in 0..<columns where (row + column) % 2 == 0 {
                let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell * 0.92, height: cell * 0.92)
                context.fill(Path(roundedRect: rect, cornerRadius: cell * 0.25), with: .color(.white.opacity(0.07)))
            }
        }
        context.fill(scaled(size, [(0, 0.78), (1, 0.52), (1, 0.57), (0, 0.83)]), with: .color(AppColor.accent))
    }

    private func road(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.5, size.height * 0.52, size.height * 0.6, Color(hex: 0xFFE6B0).opacity(0.75))
        context.fill(scaled(size, [(0, 0.6), (0.3, 0.48), (0.6, 0.62), (0.85, 0.46), (1, 0.56), (1, 1), (0, 1)]), with: .color(Color(hex: 0x2F6B4F)))
        context.fill(scaled(size, [(0.485, 0.58), (0.515, 0.58), (0.82, 1), (0.18, 1)]), with: .color(Color(hex: 0x2B2B31)))
        for index in 0..<4 {
            let y: CGFloat = 0.62 + CGFloat(index * index) * 0.035 + CGFloat(index) * 0.035
            let height: CGFloat = 0.022 + CGFloat(index) * 0.016
            let half: CGFloat = 0.003 + CGFloat(index) * 0.003
            context.fill(scaled(size, [(0.5 - half, y), (0.5 + half, y), (0.5 + half * 1.4, y + height), (0.5 - half * 1.4, y + height)]), with: .color(.white.opacity(0.9)))
        }
    }

    // MARK: Weitere Motive

    private func alpine(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.3, size.height * 0.5, size.height * 0.6, Color(hex: 0xFFE3B3).opacity(0.8))
        context.fill(scaled(size, [(0, 0.66), (0.17, 0.34), (0.31, 0.58), (0.5, 0.2), (0.7, 0.56), (0.84, 0.36), (1, 0.6), (1, 1), (0, 1)]), with: .color(Color(hex: 0x52729E)))
        context.fill(scaled(size, [(0.43, 0.34), (0.5, 0.2), (0.575, 0.34), (0.53, 0.31), (0.5, 0.36), (0.47, 0.31)]), with: .color(.white.opacity(0.92)))
        context.fill(scaled(size, [(0, 0.78), (0.22, 0.56), (0.44, 0.8), (0.63, 0.62), (0.82, 0.76), (1, 0.64), (1, 1), (0, 1)]), with: .color(Color(hex: 0x243B5E)))
        context.fill(scaled(size, [(0, 0.9), (0.4, 0.76), (0.72, 0.9), (1, 0.8), (1, 1), (0, 1)]), with: .color(Color(hex: 0x0C1526)))
        let pass = Path { path in
            path.move(to: CGPoint(x: size.width * 0.12, y: size.height * 1.02))
            path.addCurve(to: CGPoint(x: size.width * 0.4, y: size.height * 0.8),
                          control1: CGPoint(x: size.width * 0.75, y: size.height * 0.96),
                          control2: CGPoint(x: size.width * 0.15, y: size.height * 0.86))
        }
        context.stroke(pass, with: .color(Color(hex: 0xFFB347).opacity(0.9)), lineWidth: size.height * 0.018)
    }

    private func skyline(_ context: GraphicsContext, _ size: CGSize) {
        stars(context, size, count: 50)
        glow(context, size.width * 0.5, size.height * 0.95, size.height * 0.75, Color(hex: 0xFF5FA2).opacity(0.55))
        let width: CGFloat = size.width / 16
        for index in 0..<17 {
            let height: CGFloat = size.height * (0.2 + random(index + 40) * 0.42)
            let rect = CGRect(x: CGFloat(index) * width - width * 0.4, y: size.height - height, width: width * 0.94, height: height)
            context.fill(Path(rect), with: .color(Color(hex: 0x070716).opacity(0.96)))
            for row in 0..<7 {
                for column in 0..<3 where random(index * 31 + row * 7 + column) > 0.66 {
                    let y: CGFloat = rect.minY + size.height * (0.03 + CGFloat(row) * 0.065)
                    if y > size.height * 0.96 { continue }
                    let window = CGRect(x: rect.minX + width * (0.15 + CGFloat(column) * 0.25), y: y, width: width * 0.13, height: size.height * 0.022)
                    context.fill(Path(window), with: .color(Color(hex: 0xFFD98A).opacity(0.85)))
                }
            }
        }
    }

    private func lights(_ context: GraphicsContext, _ size: CGSize) {
        let colors: [Color] = [Color(hex: 0xFF3D6E), Color(hex: 0xFF9F2E), Color(hex: 0x35E6E0), Color(hex: 0x6C7BFF)]
        for index in 0..<9 {
            let shift: CGFloat = CGFloat(index) * size.height * 0.045
            let trail = Path { path in
                path.move(to: CGPoint(x: -size.width * 0.05, y: size.height * 0.95 - shift * 0.4))
                path.addCurve(to: CGPoint(x: size.width * 1.05, y: size.height * 0.08 + shift),
                              control1: CGPoint(x: size.width * 0.45, y: size.height * 0.9 - shift * 0.2),
                              control2: CGPoint(x: size.width * 0.5, y: size.height * 0.15 + shift))
            }
            let color = colors[index % colors.count]
            var halo = context
            halo.addFilter(.blur(radius: size.height * 0.035))
            halo.stroke(trail, with: .color(color.opacity(0.7)), lineWidth: size.height * 0.035)
            context.stroke(trail, with: .color(color), lineWidth: size.height * 0.008)
        }
    }

    private func flames(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.5, size.height * 1.05, size.width * 0.6, Color(hex: 0xFF6A00).opacity(0.7))
        let layers: [(Color, CGFloat, Int)] = [(Color(hex: 0xC4160F), 0.62, 0), (Color(hex: 0xFF6A00), 0.46, 50), (Color(hex: 0xFFD25A), 0.28, 90)]
        for layer in layers {
            let tongues = 11
            let step: CGFloat = size.width / CGFloat(tongues)
            let flame = Path { path in
                path.move(to: CGPoint(x: 0, y: size.height))
                for index in 0..<tongues {
                    let left: CGFloat = CGFloat(index) * step
                    let tip: CGFloat = size.height * (1 - layer.1 * (0.45 + random(index + layer.2) * 0.55))
                    path.addQuadCurve(to: CGPoint(x: left + step * 0.65, y: tip), control: CGPoint(x: left + step * 0.05, y: size.height * 0.82))
                    path.addQuadCurve(to: CGPoint(x: left + step, y: size.height * 0.93), control: CGPoint(x: left + step * 0.6, y: size.height * 0.82))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
            }
            context.fill(flame, with: .color(layer.0.opacity(0.95)))
        }
        for index in 0..<40 {
            let r: CGFloat = size.height * (0.004 + random(index + 7) * 0.008)
            context.fill(disc(random(index + 17) * size.width, random(index + 27) * size.height * 0.75, r), with: .color(Color(hex: 0xFFB84D).opacity(0.8)))
        }
    }

    private func finish(_ context: GraphicsContext, _ size: CGSize) {
        let cell: CGFloat = size.height / 9
        guard cell > 0 else { return }
        let columns = Int(size.width / cell) + 2
        for column in 0..<columns {
            let x: CGFloat = CGFloat(column) * cell
            // Die Flagge weht: jede Spalte ist leicht versetzt, Wellentäler sind dunkler.
            let wave: CGFloat = sin(CGFloat(column) * 0.42)
            let part: CGFloat = CGFloat(column) / CGFloat(columns)
            for row in -1..<10 where (row + column) % 2 == 0 {
                let y: CGFloat = CGFloat(row) * cell + wave * cell * 0.7
                let rect = CGRect(x: x, y: y, width: cell + 0.5, height: cell + 0.5)
                context.fill(Path(rect), with: .color(.white.opacity(Double((0.08 + part * 0.5) * (0.8 + wave * 0.2)))))
            }
        }
        context.fill(scaled(size, [(0, 0.82), (1, 0.66), (1, 0.74), (0, 0.9)]), with: .color(AppColor.pulse))
        context.fill(scaled(size, [(0, 0.92), (1, 0.76), (1, 0.79), (0, 0.95)]), with: .color(.white.opacity(0.9)))
    }

    private func forest(_ context: GraphicsContext, _ size: CGSize) {
        glow(context, size.width * 0.5, size.height * 0.45, size.height * 0.7, Color(hex: 0xF4FFD6).opacity(0.65))
        let rows: [(Color, CGFloat, CGFloat, Int)] = [(Color(hex: 0x2E6652), 0.78, 0.3, 0), (Color(hex: 0x184036), 0.88, 0.4, 60), (Color(hex: 0x081C18), 1.04, 0.55, 120)]
        for row in rows {
            for index in 0..<22 {
                let x: CGFloat = (CGFloat(index) + random(index + row.3) * 0.8) / 21 * size.width
                // Mitte frei lassen: dort führt der Weg durch.
                if abs(x - size.width * 0.5) < size.width * (row.1 - 0.7) * 0.45 { continue }
                let height: CGFloat = size.height * row.2 * (0.65 + random(index + row.3 + 30) * 0.7)
                let base: CGFloat = size.height * row.1
                let half: CGFloat = height * 0.24
                context.fill(polygon([CGPoint(x: x, y: base - height), CGPoint(x: x + half, y: base), CGPoint(x: x - half, y: base)]), with: .color(row.0))
            }
        }
        context.fill(scaled(size, [(0.49, 0.7), (0.51, 0.7), (0.66, 1), (0.34, 1)]), with: .color(Color(hex: 0xC9A66B).opacity(0.8)))
    }

    private func retro(_ context: GraphicsContext, _ size: CGSize) {
        stars(context, size, count: 35)
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.6)
        let radius: CGFloat = size.height * 0.4
        glow(context, center.x, center.y, size.height * 0.85, Color(hex: 0xFF8A5C).opacity(0.5))
        var sun = context
        sun.clip(to: disc(center.x, center.y, radius))
        var y: CGFloat = center.y - radius
        var gap: CGFloat = size.height * 0.006
        let band: CGFloat = size.height * 0.055
        while y < center.y + radius {
            let part: CGFloat = (y - (center.y - radius)) / (radius * 2)
            sun.fill(Path(CGRect(x: center.x - radius, y: y, width: radius * 2, height: band)),
                     with: .color(Color(hex: part < 0.34 ? 0xFFE45C : part < 0.62 ? 0xFF9F45 : 0xFF4F8B)))
            y += band + gap
            gap += size.height * 0.004
        }
        context.fill(scaled(size, [(0, 0.82), (0.2, 0.74), (0.34, 0.84), (0.66, 0.84), (0.8, 0.72), (1, 0.82), (1, 1), (0, 1)]), with: .color(Color(hex: 0x14032B)))
    }

    private func topo(_ context: GraphicsContext, _ size: CGSize) {
        let centers: [(CGFloat, CGFloat)] = [(0.18, 0.7), (0.82, 0.25)]
        for (number, center) in centers.enumerated() {
            for ring in 1...11 {
                let line = Path { path in
                    for step in 0...72 {
                        let angle: CGFloat = CGFloat(step) / 72 * 2 * .pi
                        let wobble: CGFloat = 1 + 0.16 * sin(angle * 3 + CGFloat(number) * 2) + 0.08 * sin(angle * 5 + CGFloat(ring) * 0.4)
                        let r: CGFloat = CGFloat(ring) * size.height * 0.085 * wobble
                        let point = CGPoint(x: center.0 * size.width + cos(angle) * r * 1.3, y: center.1 * size.height + sin(angle) * r)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    path.closeSubpath()
                }
                context.stroke(line, with: .color(.white.opacity(ring % 4 == 0 ? 0.34 : 0.14)), lineWidth: 1)
            }
        }
    }

    private func warp(_ context: GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        glow(context, center.x, center.y, size.height * 0.85, AppColor.pulse.opacity(0.7))
        for index in 0..<110 {
            let angle: CGFloat = random(index) * 2 * .pi
            let inner: CGFloat = size.width * (0.14 + random(index + 500) * 0.24)
            let outer: CGFloat = inner + size.width * (0.08 + random(index + 600) * 0.3)
            let ray = Path { path in
                path.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
            }
            let color: Color = index % 4 == 0 ? AppColor.pulse : .white
            context.stroke(ray, with: .color(color.opacity(Double(0.25 + random(index + 700) * 0.6))), lineWidth: size.height * (0.003 + random(index + 800) * 0.008))
        }
    }
}
