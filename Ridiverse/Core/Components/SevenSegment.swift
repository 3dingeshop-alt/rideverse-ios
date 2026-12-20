import SwiftUI

/// Sieben-Segment-Ziffern wie auf der Preistafel einer Tankstelle. Nicht leuchtende Segmente bleiben schwach sichtbar.
/// Die Farbe kommt vom Aufrufer (Anzeigetafel: feste Farben, unabhängig vom App-Design).
struct SevenSegmentText: View {
    let text: String
    let height: CGFloat
    let color: Color

    var body: some View {
        HStack(spacing: height * 0.12) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                switch character {
                case ",", ".":
                    Circle().fill(color).frame(width: height * 0.14, height: height * 0.14)
                        .frame(width: height * 0.14, height: height, alignment: .bottom)
                case " ":
                    Color.clear.frame(width: height * 0.3, height: height)
                default:
                    SevenSegmentDigit(value: character, height: height, color: color)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct SevenSegmentDigit: View {
    let value: Character
    let height: CGFloat
    let color: Color

    private static let lit: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abdeg", "3": "abcdg", "4": "bcfg",
        "5": "acdfg", "6": "acdefg", "7": "abc", "8": "abcdefg", "9": "abcdfg", "-": "g",
    ]

    var body: some View {
        let on = Self.lit[value] ?? ""
        ZStack {
            ForEach(Array("abcdefg"), id: \.self) { segment in
                SegmentShape(segment: segment, thickness: height * 0.15)
                    .fill(color.opacity(on.contains(segment) ? 1 : 0.1))
            }
        }
        .frame(width: height * 0.56, height: height)
    }

    private struct SegmentShape: Shape {
        let segment: Character
        let thickness: CGFloat

        func path(in rect: CGRect) -> Path {
            let half = thickness / 2, gap = thickness * 0.14
            let width = rect.width, height = rect.height
            switch segment {
            case "a": return horizontal(y: half, width: width)
            case "g": return horizontal(y: height / 2, width: width)
            case "d": return horizontal(y: height - half, width: width)
            case "f": return vertical(x: half, from: half + gap, to: height / 2 - gap)
            case "b": return vertical(x: width - half, from: half + gap, to: height / 2 - gap)
            case "e": return vertical(x: half, from: height / 2 + gap, to: height - half - gap)
            default: return vertical(x: width - half, from: height / 2 + gap, to: height - half - gap)
            }
        }

        private func horizontal(y: CGFloat, width: CGFloat) -> Path {
            let half = thickness / 2, start = half + thickness * 0.14, end = width - half - thickness * 0.14
            return Path { path in
                path.move(to: CGPoint(x: start, y: y))
                path.addLine(to: CGPoint(x: start + half, y: y - half))
                path.addLine(to: CGPoint(x: end - half, y: y - half))
                path.addLine(to: CGPoint(x: end, y: y))
                path.addLine(to: CGPoint(x: end - half, y: y + half))
                path.addLine(to: CGPoint(x: start + half, y: y + half))
                path.closeSubpath()
            }
        }

        private func vertical(x: CGFloat, from start: CGFloat, to end: CGFloat) -> Path {
            let half = thickness / 2
            return Path { path in
                path.move(to: CGPoint(x: x, y: start))
                path.addLine(to: CGPoint(x: x + half, y: start + half))
                path.addLine(to: CGPoint(x: x + half, y: end - half))
                path.addLine(to: CGPoint(x: x, y: end))
                path.addLine(to: CGPoint(x: x - half, y: end - half))
                path.addLine(to: CGPoint(x: x - half, y: start + half))
                path.closeSubpath()
            }
        }
    }
}
