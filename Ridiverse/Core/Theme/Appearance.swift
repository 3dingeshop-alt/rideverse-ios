import SwiftUI

/// Einstellung „Darstellung“: System (Standard), Hell oder Dunkel. Gerätelokal gespeichert.
enum AppearanceSetting: String, CaseIterable, Identifiable {
    case system, light, dark
    static let storageKey = "rideverse.appearance"
    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    var title: String {
        switch self {
        case .system: return featureText("System", "System")
        case .light: return featureText("Hell", "Light")
        case .dark: return featureText("Dunkel", "Dark")
        }
    }
}

private struct RideverseAppearanceModifier: ViewModifier {
    @AppStorage(AppearanceSetting.storageKey) private var raw = AppearanceSetting.system.rawValue
    /// Farbwelt (`RVPalette`): Bei einem Wechsel baut sich die Oberfläche neu auf, damit alle Farben neu aufgelöst werden.
    @AppStorage(RVPalette.storageKey) private var palette = RVPalette.volt.rawValue
    func body(content: Content) -> some View {
        content
            .modifier(RVRoundedFont())
            .preferredColorScheme((AppearanceSetting(rawValue: raw) ?? .system).colorScheme)
            .id(palette)
    }
}

extension View {
    /// Wendet die gespeicherte Darstellung an. Auf der App-Wurzel und auf eigenständigen Sheets verwenden.
    func rideverseAppearance() -> some View { modifier(RideverseAppearanceModifier()) }
}

/// Runde Schrift in der ganzen App (ab iOS 16.1).
private struct RVRoundedFont: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.1, *) { content.fontDesign(.rounded) } else { content }
    }
}

enum RVDesignMigration {
    /// V14: einmalig auf Neon und Dunkel umstellen. Danach gilt wieder die eigene Wahl unter ☰ → Darstellung.
    static func applyOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "rideverse.design14") else { return }
        defaults.set(RVPalette.volt.rawValue, forKey: RVPalette.storageKey)
        defaults.set(AppearanceSetting.dark.rawValue, forKey: AppearanceSetting.storageKey)
        defaults.set(true, forKey: "rideverse.design14")
    }
}
