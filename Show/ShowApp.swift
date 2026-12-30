import SwiftUI
import FirebaseCore
import GoogleSignIn

/// Vorführ-App: einmal mit Google anmelden, Daten laden, dann spielt sie von selbst ab, was RideVerse kann.
/// Antippen startet von vorn, lange drücken führt zurück zum Start.
@main
struct RideVerseShowApp: App {
    init() { FirebaseApp.configure() }
    var body: some Scene {
        WindowGroup {
            ShowHome().preferredColorScheme(.dark).persistentSystemOverlays(.hidden)
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        }
    }
}

func featureText(_ de: String, _ en: String) -> String { de }

struct ShowHome: View {
    @StateObject private var data = ShowData.shared
    @State private var playing = false

    var body: some View {
        ZStack {
            if playing {
                ShowRoot().onLongPressGesture(minimumDuration: 1.2) { playing = false }
            } else {
                setup
            }
        }
        .statusBarHidden(playing)
        .task { if data.signedIn && !data.ready { await data.load() } }
    }

    private var setup: some View {
        VStack(spacing: 18) {
            Image("IconPreview-Original").resizable().scaledToFit().frame(width: 120).clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
            Text("RideVerse Show").font(.title.bold())
            if data.signedIn {
                if data.busy { ProgressView() }
                Text(data.status).multilineTextAlignment(.center).foregroundColor(AppColor.textSecondary)
                if data.ready {
                    Button("Vorführung starten") { playing = true }.buttonStyle(.borderedProminent).controlSize(.large)
                    Text("Erst die Bildschirmaufnahme einschalten, dann starten.").font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                if !data.busy {
                    Button("Neu laden") { Task { await data.load() } }
                    Button("Abmelden") { data.signOut() }.foregroundColor(AppColor.textSecondary)
                }
            } else {
                Text("Melde dich mit demselben Google-Konto an wie in der App. Es wird nur gelesen.")
                    .multilineTextAlignment(.center).foregroundColor(AppColor.textSecondary)
                Button("Mit Google anmelden") { data.signIn() }.buttonStyle(.borderedProminent).controlSize(.large)
            }
            if let error = data.error { Text(error).font(.footnote).foregroundColor(AppColor.signal).multilineTextAlignment(.center) }
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.ignoresSafeArea())
        .tint(AppColor.pulse)
    }
}

/// Die Szenen in Reihenfolge; alle Längen sind Vielfache eines Takts.
enum Scene_: Int, CaseIterable {
    case intro, vehicles, feed, profile, map, sos, garage, calendar, assistant, camera, clubs, colors, end

    var seconds: Double {
        switch self {
        case .intro: return 6 * beat
        case .vehicles: return 5 * beat
        case .feed: return 12 * beat
        case .profile: return 8 * beat
        case .map: return 9 * beat
        case .sos: return 10 * beat
        case .garage: return 8 * beat
        case .calendar: return 8 * beat
        case .assistant: return 10 * beat
        case .camera: return 10 * beat
        case .clubs: return 8 * beat
        case .colors: return 7 * beat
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
