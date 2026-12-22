import SwiftUI

/// „2026 → 2027“: Goldring mit Lichtpunkt, kleine Feuerwerke und eine Plakette, aus der die 26 weggeschleudert wird,
/// bevor die 27 von oben hineinfällt (alle 4 Sekunden).
struct NewYearAvatarEffect: View {
    let size: CGFloat
    let time: Double

    private static let gold = [Color.yellow, Color.orange, Color.white, Color.yellow]

    var body: some View {
        ZStack {
            Circle().stroke(AngularGradient(colors: Self.gold, center: .center), lineWidth: max(2, size * 0.055))
                .frame(width: size * 1.13, height: size * 1.13)
                .rotationEffect(.degrees(time * 45))
                .shadow(color: Color.orange.opacity(0.7), radius: size * 0.08)
            glint
            ForEach(0..<3, id: \.self) { burst($0) }
            // Ganz oberhalb des Rings: unten sitzt das Plus zum Folgen.
            badge.offset(y: -size * 0.70).zIndex(1)
        }
    }

    private var glint: some View {
        let angle: Double = time * 2.4
        let radius: CGFloat = size * 0.565
        return Circle().fill(Color.white).frame(width: size * 0.08, height: size * 0.08)
            .shadow(color: .white, radius: size * 0.08)
            .offset(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
    }

    private func burst(_ index: Int) -> some View {
        let phase: Double = (time * 0.6 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
        let base: Double = Double(index) * 2.1 + 0.5
        let centerX: CGFloat = CGFloat(cos(base)) * size * 0.62
        let centerY: CGFloat = CGFloat(sin(base)) * size * 0.48
        let spread: CGFloat = size * CGFloat(0.04 + phase * 0.2)
        let color: Color = index == 0 ? .yellow : (index == 1 ? .pink : .cyan)
        return ForEach(0..<7, id: \.self) { ray in
            let angle: Double = Double(ray) * 0.897
            Circle().fill(color).frame(width: size * 0.035, height: size * 0.035)
                .offset(x: centerX + CGFloat(cos(angle)) * spread, y: centerY + CGFloat(sin(angle)) * spread)
                .opacity(1 - phase)
        }
    }

    /// 0…0,45 steht „26“, bis 0,65 fliegt die 6 davon, bis 0,8 fällt die 7 herein, danach steht „27“.
    private var badge: some View {
        let cycle: Double = time.truncatingRemainder(dividingBy: 4) / 4
        let throwOut: Double = min(1, max(0, (cycle - 0.45) / 0.2))
        let dropIn: Double = min(1, max(0, (cycle - 0.65) / 0.15))
        let digit: CGFloat = max(9, size * 0.17)
        return HStack(spacing: 0) {
            Text("202")
            ZStack {
                Text("6")
                    .rotationEffect(.degrees(throwOut * 260))
                    .offset(x: CGFloat(throwOut) * size * 0.55, y: CGFloat(throwOut * throwOut - throwOut * 1.4) * size * 0.45)
                    .opacity(cycle < 0.65 ? 1 - throwOut * 0.4 : 0)
                Text("7")
                    .offset(y: CGFloat(dropIn - 1) * size * 0.3)
                    .scaleEffect(dropIn < 1 ? 1.35 - 0.35 * CGFloat(dropIn) : 1)
                    .opacity(cycle >= 0.65 ? dropIn : 0)
            }
        }
        .font(.system(size: digit, weight: .black, design: .rounded))
        .foregroundColor(.black)
        .padding(.horizontal, size * 0.07).padding(.vertical, 2)
        .background(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom), in: Capsule())
        .shadow(color: .orange.opacity(0.8), radius: size * 0.06)
    }
}
