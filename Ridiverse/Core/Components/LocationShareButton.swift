import SwiftUI

/// Rundknopf im Composer für „Standort teilen“ (einmalig, kein laufendes Tracking). Spiegelt
/// LocationShareButton in ChatScreens.kt (Android).
struct LocationShareButton: View {
    let enabled: Bool
    let onLocation: (Double, Double) -> Void
    var onError: (String) -> Void = { _ in }

    @StateObject private var fetcher = CurrentLocationOnce()
    @State private var busy = false

    var body: some View {
        Button {
            busy = true
            Task {
                let location = await fetcher.fetch()
                busy = false
                if let location { onLocation(location.coordinate.latitude, location.coordinate.longitude) }
                else { onError(featureText("Standort konnte nicht ermittelt werden. Bitte Standortdienste einschalten.", "Could not determine your location. Please turn on location services.")) }
            }
        } label: {
            ZStack {
                if busy { ProgressView().tint(AppColor.accent) }
                else { Image(systemName: "location.fill").foregroundColor(AppColor.accent) }
            }
            .frame(width: 40, height: 40)
            .background(AppColor.surfaceElevated)
            .clipShape(Circle())
        }
        .disabled(!enabled || busy)
        .accessibilityLabel(featureText("Standort teilen", "Share location"))
    }
}
