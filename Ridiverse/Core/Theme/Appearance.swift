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
    @AppStorage(RVPalette.storageKey) private var palette = RVPalette.aurora.rawValue
    @AppStorage("rideverse.palette.customTick") private var customTick = 0
    func body(content: Content) -> some View {
        content
            .preferredColorScheme((AppearanceSetting(rawValue: raw) ?? .system).colorScheme)
            .id(palette + "-\(customTick)")
    }
}

extension View {
    /// Wendet die gespeicherte Darstellung an. Auf der App-Wurzel und auf eigenständigen Sheets verwenden.
    func rideverseAppearance() -> some View { modifier(RideverseAppearanceModifier()) }
}
