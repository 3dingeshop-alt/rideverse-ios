import SwiftUI

/// Tonlose Jahreswechsel-Startanimation 2026 → 2027 (unter 4 s, durch Antippen überspringbar).
/// Liegt nur über der Oberfläche; die App lädt dahinter weiter.
struct NewYearSplashView: View {
    let day: NewYearSplashSchedule.Day
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var start: Date?
    @State private var stillVisible = false
    @State private var didFinish = false

    private static let duration: Double = 3.7
    private static let reducedDuration: Double = 2.0
    /// Fertiges Bild (2027, Nadel auf 1, Text sichtbar) für „Bewegung reduzieren“.
    private static let stillTime: Double = 3.6

    private var headline: String {
        day == .eve ? featureText("Guten Rutsch!", "See you in 2027!") : featureText("Frohes neues Jahr!", "Happy New Year!")
    }
    private var subline: String { featureText("Allzeit gute Fahrt.", "Ride safe, always.") }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if reducedMotion {
                    scene(time: Self.stillTime, size: proxy.size).opacity(stillVisible ? 1 : 0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        scene(time: elapsed(at: timeline.date), size: proxy.size)
                    }
                }
                Text(featureText("Antippen zum Überspringen", "Tap to skip"))
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)
                    .position(x: proxy.size.width / 2, y: proxy.size.height - RVSpacing.xxxl * 2)
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("2027. " + headline + " " + subline))
        .accessibilityHint(Text(featureText("Antippen zum Überspringen", "Tap to skip")))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish() }
        .task {
            start = Date()
            if reducedMotion { withAnimation(.easeOut(duration: RVMotion.medium)) { stillVisible = true } }
            let seconds = reducedMotion ? Self.reducedDuration : Self.duration
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { finish() }
        }
    }

    private func elapsed(at date: Date) -> Double {
        guard let start else { return 0 }
        return max(0, date.timeIntervalSince(start))
    }

    private func scene(time: Double, size: CGSize) -> some View {
        let radius: CGFloat = min(size.width * 0.40, size.height * 0.24, 180)
        let center = CGPoint(x: size.width / 2, y: size.height * 0.40)
        let dialIn: Double = min(1, time / 0.4)
        let textIn: Double = min(1, max(0, (time - 2.3) / 0.45))
        return ZStack {
            Canvas { context, _ in
                NewYearTachoDrawing(center: center, radius: radius, time: time).draw(in: context)
            }
            .opacity(dialIn)
            .scaleEffect(0.92 + 0.08 * CGFloat(dialIn), anchor: UnitPoint(x: 0.5, y: 0.40))
            VStack(spacing: RVSpacing.s) {
                Text(headline).font(RVType.display).foregroundColor(AppColor.onMedia)
                Text(subline).font(.subheadline).foregroundColor(AppColor.gold)
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .frame(width: max(0, size.width - RVSpacing.xxl * 2))
            .opacity(textIn)
            .offset(y: CGFloat(1 - textIn) * RVSpacing.l)
            .position(x: center.x, y: center.y + radius + RVSpacing.xxxl * 2)
        }
        .frame(width: size.width, height: size.height)
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        onFinished()
    }
}
