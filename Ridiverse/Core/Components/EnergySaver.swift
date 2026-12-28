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

/// true im Stromsparmodus oder bei stark überhitztem iPhone: Daueranimationen zeigen dann ein Standbild.
@MainActor final class EnergySaver: ObservableObject {
    static let shared = EnergySaver()
    @Published private(set) var active = false
    /// true, sobald iOS das iPhone als heiß meldet (Stufe „serious“, vor dem Überhitzen): Animationen laufen weiter, aber mit
    /// weniger Bildern pro Sekunde, und der Feed zeigt hinter dem Video ein ruhiges statt ein mitlaufendes Hintergrundbild.
    @Published private(set) var warm = false
    /// true ab der ersten Erwärmung („fair“): Nur der mitlaufende, weichgezeichnete Videohintergrund ruht dann schon.
    /// Er ist der teuerste Teil im Feed; früher anhalten heißt, das iPhone wird gar nicht erst heiß.
    @Published private(set) var mild = false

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
        let hot = info.thermalState == .critical
        let value = info.isLowPowerModeEnabled || hot
        if active != value { active = value }
        let warmNow = hot || info.thermalState == .serious
        if warm != warmNow { warm = warmNow }
        let mildNow = warmNow || info.isLowPowerModeEnabled || info.thermalState == .fair
        if mild != mildNow { mild = mildNow }
    }
}
