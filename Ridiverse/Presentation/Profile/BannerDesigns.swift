import SwiftUI

/// Fertige Banner-Motive. Sie werden auf dem Gerät zu einem normalen Bild gezeichnet und wie ein eigenes Foto hochgeladen –
/// dadurch sehen sie auch ältere App-Versionen und Android.
enum BannerDesign: String, CaseIterable, Identifiable {
    case palette, sunset, night, neon, aurora, stripes, carbon, road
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
        }
    }

    /// Verlauf von oben nach unten (Motivfarben, unabhängig von der Farbwelt).
    var sky: [Color] {
        switch self {
        case .palette: return [AppColor.accent, AppColor.surface]
        case .sunset: return [Color(hex: 0x2B1055), Color(hex: 0xD53369), Color(hex: 0xFFB347)]
        case .night: return [Color(hex: 0x050816), Color(hex: 0x14264D)]
        case .neon: return [Color(hex: 0x12002B), Color(hex: 0x3A0066)]
        case .aurora: return [Color(hex: 0x02111B), Color(hex: 0x05384A)]
        case .stripes: return [Color(hex: 0x14141A), Color(hex: 0x26262E)]
        case .carbon: return [Color(hex: 0x1C1C1E), Color(hex: 0x08080A)]
        case .road: return [Color(hex: 0x1B3A5C), Color(hex: 0x6FA8C9)]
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

    private func paletteMotif(_ context: GraphicsContext, _ size: CGSize) {
        for index in 0..<6 {
            let r: CGFloat = size.height * (0.18 + random(index) * 0.45)
            let path = disc(random(index + 10) * size.width, random(index + 20) * size.height, r)
            context.fill(path, with: .color(.white.opacity(0.07)))
            context.stroke(path, with: .color(.white.opacity(0.14)), lineWidth: 1)
        }
    }

    private func sunset(_ context: GraphicsContext, _ size: CGSize) {
        context.fill(disc(size.width * 0.68, size.height * 0.62, size.height * 0.24), with: .color(Color(hex: 0xFFE08A)))
        context.fill(scaled(size, [(0, 0.78), (0.18, 0.55), (0.36, 0.72), (0.52, 0.6), (0.78, 0.82), (1, 0.62), (1, 1), (0, 1)]), with: .color(Color(hex: 0x4A1942).opacity(0.9)))
        context.fill(scaled(size, [(0, 0.86), (0.3, 0.72), (0.55, 0.88), (0.82, 0.74), (1, 0.84), (1, 1), (0, 1)]), with: .color(Color(hex: 0x1A0A24)))
    }

    private func night(_ context: GraphicsContext, _ size: CGSize) {
        stars(context, size, count: 90)
        context.fill(disc(size.width * 0.8, size.height * 0.34, size.height * 0.12), with: .color(Color(hex: 0xF4F1DE)))
        context.fill(disc(size.width * 0.775, size.height * 0.31, size.height * 0.11), with: .color(Color(hex: 0x0A1230)))
        context.fill(scaled(size, [(0, 0.84), (0.22, 0.62), (0.4, 0.82), (0.66, 0.56), (1, 0.86), (1, 1), (0, 1)]), with: .color(.black.opacity(0.75)))
    }

    private func neon(_ context: GraphicsContext, _ size: CGSize) {
        let horizon: CGFloat = size.height * 0.56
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
        context.fill(scaled(size, [(0, 0.6), (0.3, 0.48), (0.6, 0.62), (0.85, 0.46), (1, 0.56), (1, 1), (0, 1)]), with: .color(Color(hex: 0x2F6B4F)))
        context.fill(scaled(size, [(0.485, 0.58), (0.515, 0.58), (0.82, 1), (0.18, 1)]), with: .color(Color(hex: 0x2B2B31)))
        for index in 0..<4 {
            let y: CGFloat = 0.62 + CGFloat(index * index) * 0.035 + CGFloat(index) * 0.035
            let height: CGFloat = 0.022 + CGFloat(index) * 0.016
            let half: CGFloat = 0.003 + CGFloat(index) * 0.003
            context.fill(scaled(size, [(0.5 - half, y), (0.5 + half, y), (0.5 + half * 1.4, y + height), (0.5 - half * 1.4, y + height)]), with: .color(.white.opacity(0.9)))
        }
    }
}
