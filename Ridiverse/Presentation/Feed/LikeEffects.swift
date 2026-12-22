import SwiftUI

extension Int {
    /// Kurze Zählerschreibweise in der Sprache des Geräts (englisch z. B. „12.5K“).
    var compactCount: String { formatted(.number.notation(.compactName).precision(.fractionLength(0...1))) }
}

/// Zähler, dessen Ziffern beim Ändern weich umrollen.
struct RollingCount: View {
    let value: Int
    var body: some View {
        Text(value.compactCount)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(RVMotion.settle, value: value)
    }
}

/// Einmaliger Ring mit wegfliegenden Punkten. Neu gestartet wird er über eine neue `.id`.
private struct LikeSparks: View {
    let size: CGFloat
    @State private var progress: CGFloat = 0
    private let colors: [Color] = [AppColor.heart, AppColor.pulse, AppColor.gold]

    private func spark(_ index: Int) -> some View {
        let angle: Double = Double(index) * (Double.pi / 4)
        let distance: CGFloat = size * progress
        let x: CGFloat = CGFloat(cos(angle)) * distance
        let y: CGFloat = CGFloat(sin(angle)) * distance
        let dot: CGFloat = size * 0.14
        let color: Color = colors[index % colors.count]
        return Circle().fill(color).frame(width: dot, height: dot).offset(x: x, y: y)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppColor.heart, lineWidth: max(0.5, size * 0.12 * (1 - progress)))
                .frame(width: size * (0.5 + progress), height: size * (0.5 + progress))
            ForEach(0..<8, id: \.self) { index in
                spark(index)
            }
        }
        .opacity(Double(1 - progress))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.55)) { progress = 1 } }
    }
}

/// Herz, das beim Liken auffedert und Funken wirft – nie beim ersten Anzeigen und nicht bei „Bewegung reduzieren“.
struct LikeHeart: View {
    let liked: Bool
    var size: CGFloat = 18
    var idleIcon = "heart"
    var idleColor: Color = AppColor.textSecondary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = 0
    @State private var scale: CGFloat = 1

    var body: some View {
        Image(systemName: liked ? "heart.fill" : idleIcon)
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(liked ? AppColor.heart : idleColor)
            .scaleEffect(scale)
            .overlay { if burst > 0 { LikeSparks(size: size * 1.5).id(burst) } }
            .onChange(of: liked) { isOn in
                guard isOn, !reduceMotion else { return }
                burst += 1
                withAnimation(.easeOut(duration: 0.09)) { scale = 1.35 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.42)) { scale = 1 }
                }
            }
    }
}

/// Ein Doppeltipp im Video.
struct HeartTap: Identifiable {
    let id = UUID()
    let point: CGPoint
    /// Leichte Schräglage, damit mehrere Herzen lebendig wirken.
    let tilt = Double.random(in: -18...18)
}

/// Großes Herz an der Stelle des Doppeltipps; steigt auf und verblasst.
struct HeartTapView: View {
    let tap: HeartTap
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var leaving = false

    var body: some View {
        ZStack {
            if shown && !reduceMotion { LikeSparks(size: 96) }
            Image(systemName: "heart.fill")
                .font(.system(size: 92))
                .foregroundStyle(LinearGradient(colors: [AppColor.heart, AppColor.signal], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        }
        .rotationEffect(.degrees(tap.tilt))
        .scaleEffect(shown ? (leaving ? 1.25 : 1) : 0.4)
        .opacity(shown && !leaving ? 1 : 0)
        .offset(y: leaving && !reduceMotion ? -90 : 0)
        .position(tap.point)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { shown = true }
            try? await Task.sleep(nanoseconds: 520_000_000)
            withAnimation(.easeIn(duration: 0.32)) { leaving = true }
            try? await Task.sleep(nanoseconds: 340_000_000)
            onDone()
        }
    }
}
