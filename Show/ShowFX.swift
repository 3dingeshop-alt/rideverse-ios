import SwiftUI

/// Ein Takt bei 120 BPM. Alle Szenen sind ein Vielfaches davon, damit Musik mit 120 BPM genau auf den Schnitt passt.
let beat = 0.5

/// Jede Szene kommt anders herein: Schlag, Farbversatz, Wackeln, weißer Blitz und langsame Kamerafahrt.
struct Entrance: ViewModifier {
    let style: Int
    let t: Double
    let length: Double

    func body(content: Content) -> some View {
        let p = ease(t, 0, 0.42), left = 1 - p
        let punch = max(0, 1 - t / 0.34)
        let shake = CGFloat(sin(t * 95)) * CGFloat(14 * max(0, 1 - t / 0.28))
        GeometryReader { geo in
            content
                .frame(width: geo.size.width, height: geo.size.height)
                .layerEffect(ShaderLibrary.hit(.float2(geo.size), .float(punch * punch), .float(t)), maxSampleOffset: CGSize(width: 90, height: 90), isEnabled: punch > 0.01)
                .scaleEffect(scale(left) * (1 + 0.05 * t / max(1, length)))
                .rotationEffect(.degrees(style % 4 == 2 ? -9 * left : 0))
                .rotation3DEffect(.degrees(style % 4 == 3 ? 55 * left : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .offset(x: (style % 4 == 1 ? geo.size.width * left : 0) + shake, y: style % 4 == 0 ? 0 : shake * 0.4)
                .blur(radius: style % 4 == 1 ? 18 * left : 0)
                .overlay(Color.white.opacity(max(0, 0.75 - t * 6)).allowsHitTesting(false))
        }
    }

    private func scale(_ left: Double) -> CGFloat {
        switch style % 4 {
        case 0: return CGFloat(1 + 0.45 * left)
        case 2: return CGFloat(1 - 0.35 * left)
        default: return 1
        }
    }
}

/// Fahrtstreifen, die nach unten vorbeiziehen.
struct SpeedLines: View {
    let t: Double
    var color: Color = .white
    var body: some View {
        Canvas { g, size in
            for i in 0..<34 {
                let seed = Double((i * 7919) % 1000) / 1000
                let speed = 0.5 + Double((i * 331) % 100) / 100 * 1.4
                let y = (seed * 3 + t * speed).truncatingRemainder(dividingBy: 1.3) / 1.3
                let x = Double((i * 4271) % 1000) / 1000
                let rect = CGRect(x: x * size.width, y: y * (size.height + 200) - 100, width: 2, height: 30 + 90 * speed)
                g.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color.opacity(0.06 + 0.12 * seed)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Funken, die einmal aus der Mitte sprühen.
struct Burst: View {
    let t: Double
    let at: Double
    var color: Color = AppColor.pulse
    var body: some View {
        Canvas { g, size in
            let p = t - at
            guard p > 0, p < 1.1 else { return }
            for i in 0..<60 {
                let angle = Double(i) * 2.39996
                let speed = 120 + Double((i * 97) % 260)
                let distance = speed * (1 - pow(1 - min(1, p), 3))
                let x = size.width / 2 + cos(angle) * distance
                let y = size.height / 2 + sin(angle) * distance + 260 * p * p
                let r = 7 * max(0, 1 - p / 1.1)
                g.fill(Path(ellipseIn: CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)), with: .color(i % 3 == 0 ? .white : color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Überschrift, deren Wörter einzeln einschlagen.
struct SlamTitle: View {
    let text: String
    let t: Double
    var size: CGFloat = 38
    var delay: Double = 0.1
    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        WordFlow(spacing: 10) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                let p = ease(t, delay + Double(i) * 0.12, 0.3)
                Text(word).font(.system(size: size, weight: .heavy).width(.expanded)).foregroundColor(.white)
                    .scaleEffect(2.4 - 1.4 * p, anchor: .center).opacity(p).blur(radius: 10 * (1 - p))
                    .rotationEffect(.degrees(Double(i % 2 == 0 ? -8 : 8) * (1 - p)))
            }
        }
    }
}

/// Wörter nebeneinander mit Zeilenumbruch.
struct WordFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        return CGSize(width: width, height: arrange(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing; line = max(line, size.height)
        }
        return (points, y + line)
    }
}
