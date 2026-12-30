import SwiftUI

/// Vorführ-App: spielt beim Start von selbst ab, was RideVerse kann. Alles darin sind erfundene Beispiele,
/// kein Konto, kein Server, keine echten Personen oder Orte. Antippen startet von vorn.
@main
struct RideVerseShowApp: App {
    var body: some Scene {
        WindowGroup { ShowRoot().preferredColorScheme(.dark).statusBarHidden(true).persistentSystemOverlays(.hidden) }
    }
}

func featureText(_ de: String, _ en: String) -> String { de }

/// Die Szenen in Reihenfolge mit ihrer Dauer in Sekunden.
enum Scene_: Int, CaseIterable {
    case intro, vehicles, feed, map, sos, garage, calendar, assistant, camera, clubs, colors, end

    var seconds: Double {
        switch self {
        case .intro: return 2.8
        case .vehicles: return 3.0
        case .feed: return 5.0
        case .map: return 5.0
        case .sos: return 5.0
        case .garage: return 4.5
        case .calendar: return 4.0
        case .assistant: return 5.5
        case .camera: return 4.5
        case .clubs: return 4.0
        case .colors: return 3.6
        case .end: return 6.0
        }
    }
}

struct ShowRoot: View {
    @State private var scene: Scene_?
    @State private var run = 0

    var body: some View {
        ZStack {
            Color.black
            if let scene {
                SceneView(scene: scene)
                    .id("\(run)-\(scene.rawValue)")
                    .transition(.asymmetric(insertion: .scale(scale: 1.12).combined(with: .opacity), removal: .opacity))
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { run += 1 }
        .task(id: run) { await play() }
    }

    private func play() async {
        UserDefaults.standard.set(RVPalette.aurora.rawValue, forKey: RVPalette.storageKey)
        scene = nil
        guard await pause(1.5) else { return }
        for next in Scene_.allCases {
            withAnimation(.easeOut(duration: 0.28)) { scene = next }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            guard await pause(next.seconds) else { return }
        }
    }
}

/// `false`, wenn neu gestartet wurde.
func pause(_ seconds: Double) async -> Bool {
    (try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))) != nil
}
