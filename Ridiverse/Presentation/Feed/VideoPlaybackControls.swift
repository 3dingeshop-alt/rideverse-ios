import SwiftUI
import AVFoundation

/// Verbindet den Player einer Feed-Seite mit Fortschrittsbalken und Tempo-Anzeige. Die Seite selbst beobachtet
/// dieses Objekt nicht, damit der Fortschritt nicht laufend die ganze Seite neu aufbaut.
final class VideoPlayback: ObservableObject {
    @Published private(set) var fraction: Double = 0
    @Published private(set) var isScrubbing = false
    /// Gedrückt halten = 2x.
    @Published var isFast = false
    /// Soll das Video laut Seite gerade laufen? Setzt der Player; danach richtet sich das Fortsetzen nach dem Spulen.
    var wantsPlay = false

    private var player: AVPlayer?
    private var timeObserver: Any?

    func bind(_ newPlayer: AVPlayer) {
        unbind()
        player = newPlayer
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self, !self.isScrubbing, let duration = self.duration else { return }
            let next = min(1, max(0, time.seconds / duration))
            // Unter einem Bildpunkt Unterschied nichts neu zeichnen (lange Videos).
            if abs(next - self.fraction) >= 0.002 { self.fraction = next }
        }
    }

    func unbind() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player = nil
    }

    private var duration: Double? {
        guard let seconds = player?.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    func scrub(to value: Double) {
        guard let duration else { return }
        if !isScrubbing {
            isScrubbing = true
            player?.pause()
        }
        // Nicht ganz bis ans Ende, sonst gilt das Video mitten im Ziehen als fertig.
        fraction = min(0.99, max(0, value))
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        player?.seek(to: CMTime(seconds: fraction * duration, preferredTimescale: 600),
                     toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        if wantsPlay { player?.play() }
    }
}

/// Dünner Balken über der Tab-Leiste (in der freien Zone unter Beschreibung und Aktionsleiste) sowie der 2x-Hinweis.
struct VideoPlaybackOverlay: View {
    @ObservedObject var playback: VideoPlayback
    let bottomInset: CGFloat

    @GestureState private var dragging = false

    var body: some View {
        ZStack {
            if playback.isFast {
                Label(featureText("2x Tempo", "2x speed"), systemImage: "forward.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 150)
                    .allowsHitTesting(false)
            }
            bar
                .padding(.horizontal, 16)
                .padding(.bottom, bottomInset + 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            let height: CGFloat = playback.isScrubbing ? 6 : 2
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(height: height)
                Capsule().fill(playback.isScrubbing ? AppColor.accent : Color.white.opacity(0.85))
                    .frame(width: geo.size.width * CGFloat(playback.fraction), height: height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            // Tippen auf den Balken soll nicht zusätzlich pausieren.
            .onTapGesture {}
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { drag in
                        // Nur waagerechtes Ziehen spult; senkrechtes Wischen gehört dem Pager.
                        guard playback.isScrubbing || abs(drag.translation.width) > abs(drag.translation.height),
                              geo.size.width > 0 else { return }
                        playback.scrub(to: Double(drag.location.x / geo.size.width))
                    }
            )
        }
        .frame(height: 20)
        // Greift auch, wenn die Geste abgebrochen statt beendet wird.
        .onChange(of: dragging) { active in if !active { playback.endScrub() } }
        .accessibilityElement()
        .accessibilityLabel(featureText("Videoposition", "Video position"))
        .accessibilityValue("\(Int(playback.fraction * 100)) %")
        .accessibilityAdjustableAction { direction in
            playback.scrub(to: playback.fraction + (direction == .increment ? 0.1 : -0.1))
            playback.endScrub()
        }
    }
}
