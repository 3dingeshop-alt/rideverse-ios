import SwiftUI

/// Kleines „Plus“-Abzeichen für Hinweise und Funktionen, die Rideverse Plus voraussetzen.
/// Farben und Abstände nur aus dem Theme; Text nutzt `onBrand` (Kontrast in jeder Farbwelt, Hell und Dunkel).
struct PlusBadge: View {
    enum Size { case small, regular }

    var size: Size = .small

    var body: some View {
        HStack(spacing: RVSpacing.xs) {
            Image(systemName: "sparkles")
            Text(featureText("Freigeschaltet", "Unlocked"))
        }
        .font((size == .small ? Font.caption2 : Font.footnote).weight(.bold))
        .foregroundColor(AppColor.onBrand)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, size == .small ? RVSpacing.s : RVSpacing.m)
        .padding(.vertical, RVSpacing.xs / 2)
        .background(AppColor.brandGradient, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(featureText("Freigeschaltet", "Unlocked"))
    }
}
