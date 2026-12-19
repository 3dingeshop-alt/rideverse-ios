import SwiftUI
import AVFoundation
import FirebaseCore

@main
struct RidiverseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var authViewModel = AuthViewModel()

    init() {
        Self.revertDesign14()
        // Größerer Bild-Cache für Profilbilder, Garage und Vorschaubilder (Standard: 512 KB / 10 MB).
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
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

    /// Build 100 hatte einmalig auf „Neon“ und Dunkel umgestellt: zurück auf den Standard.
    private static func revertDesign14() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "rideverse.design14"), !defaults.bool(forKey: "rideverse.design14.reverted") else { return }
        if defaults.string(forKey: RVPalette.storageKey) == "volt" {
            defaults.set(RVPalette.aurora.rawValue, forKey: RVPalette.storageKey)
            defaults.set(AppearanceSetting.system.rawValue, forKey: AppearanceSetting.storageKey)
        }
        defaults.set(true, forKey: "rideverse.design14.reverted")
    }

    var body: some Scene {
        WindowGroup {
            if FirebaseApp.app() == nil {
                ConfigMissingView()
            } else {
                RootView()
                    .environmentObject(authViewModel)
                    .tint(AppColor.accent)
                    .modifier(IOSPresenceLifecycle(uid: authViewModel.currentUser?.isBanned == true || authViewModel.needsEmailVerification ? nil : authViewModel.currentUser?.uid, onDeviceRevoked: { authViewModel.logout() }))
            }
        }
    }

    private static func configureAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = UIColor(AppColor.surface)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        // Systemfarbe statt Weiß: im hellen Modus sonst unsichtbare Überschriften.
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.label]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }
}

/// Wird statt eines Absturzes gezeigt, wenn die Firebase-Konfigurationsdatei im Build fehlt.
struct ConfigMissingView: View {
    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(AppColor.warning)
                Text("Firebase-Konfiguration fehlt")
                    .font(.title3.bold())
                    .foregroundColor(AppColor.textPrimary)
                Text("Die Datei GoogleService-Info.plist wurde nicht mit in die App gebaut. Lege sie in den Ordner Ridiverse/Resources, bevor du den Build startest (siehe README_IOS.md).")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .rideverseAppearance()
    }
}


/// Account changes are independent of tabs, sheets and full-screen editors.
@MainActor private struct IOSPresenceLifecycle: ViewModifier {
    let uid: String?
    let onDeviceRevoked: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { update() }
            .onChange(of: uid) { _ in update() }
            // Beim Zurückkehren in die App erneut anmelden: Ein abgemeldetes Gerät wird so sofort ausgeloggt.
            .onChange(of: scenePhase) { phase in if phase == .active { update() } }
    }
    @MainActor private func update() {
        IOSOnlinePresence.shared.updateProfile(uid: uid)
        // Gerät beim Server anmelden; wurde es in „Geräte & Sitzungen“ abgemeldet, meldet es sich hier selbst ab.
        if uid != nil { Task { if await DeviceSessions.register() { onDeviceRevoked() } } }
    }
}
