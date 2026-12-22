import SwiftUI

private struct RVPageVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Tabs bleiben nach dem Verlassen im Speicher und bekommen kein `onDisappear`. Alles, was dauerhaft läuft
    /// (Animation, Ortung, Abfragen), hält bei `false` an. Gesetzt in `RootView`.
    var rvPageVisible: Bool {
        get { self[RVPageVisibleKey.self] }
        set { self[RVPageVisibleKey.self] = newValue }
    }
}

/// true im Stromsparmodus oder wenn das iPhone schon warm ist: Daueranimationen zeigen dann ein Standbild.
@MainActor final class EnergySaver: ObservableObject {
    static let shared = EnergySaver()
    @Published private(set) var active = false

    private init() {
        update()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in EnergySaver.shared.update() }
            }
        }
    }

    private func update() {
        let info = ProcessInfo.processInfo
        let hot = info.thermalState == .serious || info.thermalState == .critical
        let value = info.isLowPowerModeEnabled || hot
        if active != value { active = value }
    }
}
