import SwiftUI

/// Start-Animation: Nachtfahrt einer Simson S51 (Vektor-Illustration, keine Bild-Assets) mit der
/// Wortmarke darüber – dieselbe Szene und Zeitachse wie auf Android. Die Zeit läuft linear; Tempo,
/// Einfahrt und Ausfahrt gestaltet `SplashTimeline`. Erst nach Ende der Fahrt wird `onFinished`
/// aufgerufen und die App geht weiter.
struct SplashView: View {
    let onFinished: () -> Void

    @State private var startDate = Date()
    @State private var renderer = SplashRenderer()

    var body: some View {
        let tagline = VehicleCategory.categoriesSummary
        return TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startDate)
            let progress = CGFloat(min(max(elapsed / SplashTimeline.durationSeconds, 0), 1))
            Canvas { context, size in
                renderer.draw(context, size: size, progress: progress, tagline: tagline)
            }
            .ignoresSafeArea()
        }
        .background(SplashPalette.background.ignoresSafeArea())
        // Markenmoment: Splash bleibt in beiden Modi dunkel.
        .environment(\.colorScheme, .dark)
        .accessibilityElement()
        .accessibilityLabel("Rideverse")
        .onAppear { startDate = Date() }
        .task {
            let total = SplashTimeline.durationSeconds + SplashTimeline.holdAfterRideSeconds
            try? await Task.sleep(nanoseconds: UInt64(total * 1_000_000_000))
            onFinished()
        }
    }
}
