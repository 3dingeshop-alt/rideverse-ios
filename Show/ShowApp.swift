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
        case .intro: return 6 * beat
        case .vehicles: return 5 * beat
        case .feed: return 9 * beat
        case .map: return 9 * beat
        case .sos: return 10 * beat
        case .garage: return 8 * beat
        case .calendar: return 7 * beat
        case .assistant: return 10 * beat
        case .camera: return 8 * beat
        case .clubs: return 7 * beat
        case .colors: return 6 * beat
        case .end: return 12 * beat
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
                SceneView(scene: scene).id("\(run)-\(scene.rawValue)")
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
            scene = next
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            guard await pause(next.seconds) else { return }
        }
    }
}

/// `false`, wenn neu gestartet wurde.
func pause(_ seconds: Double) async -> Bool {
    (try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))) != nil
}
