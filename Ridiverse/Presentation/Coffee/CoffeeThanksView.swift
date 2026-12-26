import SwiftUI

/// Bildschirmfüllendes Dankeschön nach dem Kauf. Bleibt stehen, bis man es schließt; danach läuft nichts weiter (Akku).
struct CoffeeThanksView: View {
    let coffee: CoffeeSize
    /// Admin-Vorschau: Es wurde nichts gekauft.
    var preview = false
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var renderer = CoffeeThanksRenderer()
    @State private var start: Date?
    @State private var finished = false
    @State private var canClose = false

    private var total: Double { CoffeeThanksTimeline.total(coffee) }

    var body: some View {
        GeometryReader { proxy in
            if reducedMotion {
                scene(total, proxy.size)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: finished)) { timeline in
                    scene(elapsed(at: timeline.date), proxy.size)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(featureText("Danke für deinen Kaffee!", "Thank you for the coffee!")))
        .overlay(alignment: .bottom) { if canClose { closeButton } }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task { await run() }
    }

    private var closeButton: some View {
        VStack(spacing: RVSpacing.s) {
            if preview {
                Text(featureText("Vorschau – es wurde nichts gekauft", "Preview – nothing was purchased"))
                    .font(.footnote).foregroundColor(AppColor.onMediaMuted)
            }
            Button(action: onDone) {
                Text(featureText("Weiter geht's", "Let's ride"))
                    .font(.headline).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, RVSpacing.xxxl).padding(.vertical, RVSpacing.m)
                    .background(AppColor.brandGradient, in: Capsule())
            }
            .buttonStyle(RVPressStyle())
        }
        .padding(.bottom, RVSpacing.xl)
        .transition(.opacity)
    }

    private func scene(_ time: Double, _ size: CGSize) -> some View {
        CoffeeThanksScene(coffee: coffee, time: time, size: size, renderer: renderer)
    }

    private func elapsed(at date: Date) -> Double {
        guard let start else { return 0 }
        return finished ? total : min(total, max(0, date.timeIntervalSince(start)))
    }

    private func run() async {
        start = Date()
        if reducedMotion { finished = true; canClose = true; RVHaptic.success(); return }
        guard await pause(CoffeeThanksTimeline.landed - 0.25) else { return }
        RVHaptic.light()
        guard await pause(CoffeeThanksTimeline.burst - CoffeeThanksTimeline.landed + 0.25) else { return }
        RVHaptic.success()
        guard await pause(0.9) else { return }
        withAnimation(RVMotion.fade) { canClose = true }
        guard await pause(total - CoffeeThanksTimeline.burst - 0.9) else { return }
        finished = true
    }

    /// false, wenn die Ansicht inzwischen geschlossen wurde.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        return !Task.isCancelled
    }
}
