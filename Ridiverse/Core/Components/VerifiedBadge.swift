import SwiftUI

/// Gezackte Siegel-Form (Starburst) für das Verifizierungs-Emblem.
private struct SealShape: Shape {
    var points: Int = 12
    var innerRatio: CGFloat = 0.84

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRatio
        for i in 0..<(points * 2) {
            let radius = i % 2 == 0 ? outer : inner
            let angle = (Double.pi / Double(points)) * Double(i) - Double.pi / 2
            let point = CGPoint(
                x: center.x + radius * CGFloat(cos(angle)),
                y: center.y + radius * CGFloat(sin(angle))
            )
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// Verifizierungs-Emblem: Gold->Orange-Verlauf, heller Innenring, dunkler Haken (wie auf Android).
struct VerifiedBadge: View {
    var size: CGFloat = 20
    var green = false

    var body: some View {
        ZStack {
            SealShape()
                .fill(LinearGradient(
                    colors: green ? [AppColor.verifiedGreen, AppColor.verifiedGreen] : [AppColor.gold, AppColor.orange],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            Circle()
                .stroke(Color.white.opacity(0.55), lineWidth: size * 0.05)
                .frame(width: size * 0.66, height: size * 0.66)
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.46, weight: .heavy))
                .foregroundColor(green ? AppColor.onVerifiedGreen : AppColor.onGold)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(green ? featureText("Grünes Abzeichen", "Green badge") : featureText("Verifiziert", "Verified"))
    }
}

/// Zeichen des Partners Weserblech, gleich groß wie der gelbe Haken.
struct WeserblechBadge: View {
    var size: CGFloat = 20

    var body: some View {
        Image("WeserblechBadge")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("Weserblech")
    }
}
