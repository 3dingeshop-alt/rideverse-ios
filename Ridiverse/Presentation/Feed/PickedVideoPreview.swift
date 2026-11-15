import SwiftUI
import AVKit

/// Vorschau des im Erstellen-Dialog gewählten Videos: Player mit Bedienleiste, startet nicht von selbst.
/// Reine Anzeige – Auswahl, Upload und Entwurf bleiben im `CreatePostSheet`. Spiegel zu Android `PickedVideoPreview`.
struct PickedVideoPreview: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player)
            } else {
                AppColor.surfaceElevated.overlay(ProgressView().tint(AppColor.accent))
            }
        }
        .frame(height: 260)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .accessibilityLabel(featureText("Vorschau des gewählten Videos", "Preview of the selected video"))
        .onAppear { if player == nil { player = AVPlayer(url: url) } }
        .onChange(of: url) { newURL in
            player?.pause()
            player = AVPlayer(url: newURL)
        }
        .onDisappear { player?.pause() }
    }
}
