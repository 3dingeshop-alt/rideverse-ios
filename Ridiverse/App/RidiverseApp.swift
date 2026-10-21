import SwiftUI
import AVFoundation
import FirebaseCore

@main
struct RidiverseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var authViewModel = AuthViewModel()

    init() {
        // Ohne GoogleService-Info.plist würde FirebaseApp.configure() die App sofort abstürzen
        // lassen – stattdessen zeigt die App einen erklärenden Hinweis (siehe ConfigMissingView).
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }

        // Videos sollen auch bei aktivem Stumm-Schalter Ton haben (wie bei TikTok).
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        Self.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            if FirebaseApp.app() == nil {
                ConfigMissingView()
            } else {
                RootView()
                    .environmentObject(authViewModel)
                    .tint(AppColor.volt)
            }
        }
    }

    private static func configureAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = UIColor(AppColor.surfaceDark)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }
}

/// Wird statt eines Absturzes gezeigt, wenn die Firebase-Konfigurationsdatei im Build fehlt.
struct ConfigMissingView: View {
    var body: some View {
        ZStack {
            AppColor.backgroundDark.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(AppColor.warning)
                Text("Firebase-Konfiguration fehlt")
                    .font(.title3.bold())
                    .foregroundColor(AppColor.onDark)
                Text("Die Datei GoogleService-Info.plist wurde nicht mit in die App gebaut. Lege sie in den Ordner Ridiverse/Resources, bevor du den Build startest (siehe README_IOS.md).")
                    .font(.subheadline)
                    .foregroundColor(AppColor.onDarkMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .preferredColorScheme(.dark)
    }
}
