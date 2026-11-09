import SwiftUI
import UIKit

/// Rideverse-Farben. Markenidentität: Volt-Grün als Signatur, Elektro-Cyan als zweiter Akzent.
/// Flächen- und Textfarben sind **dynamisch** (Hell/Dunkel) und folgen der Einstellung „Darstellung“.
/// Android spiegelt dieselben Namen und Werte in `core/theme/Color.kt`.
enum AppColor {
    // MARK: Marke (in beiden Modi gleich, für Flächen/Füllungen)
    static let volt = Color(hex: 0xC6FF3D)
    static let voltDeep = Color(hex: 0x8FD400)
    static let cyan = Color(hex: 0x35E6E0)
    static let magenta = Color(hex: 0xFF3D7F)
    static let blueChip = Color(hex: 0x1D9BF0)
    static let gold = Color(hex: 0xFFD25A)
    static let orange = Color(hex: 0xFF8A1F)
    static let onGold = Color(hex: 0x2B1700)
    /// Text/Icons auf Volt- bzw. Marken-Flächen (Buttons, Badges, Chips).
    static let onBrand = Color(hex: 0x06110A)

    // MARK: Semantische Farben (dynamisch)
    static let background = dynamic(light: 0xF6F7F9, dark: 0x07080B)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x13151A)
    static let surfaceElevated = dynamic(light: 0xEFF1F5, dark: 0x1B1E25)
    static let textPrimary = dynamic(light: 0x12141A, dark: 0xF3F5F7)
    static let textSecondary = dynamic(light: 0x5B616E, dark: 0x9AA0AC)
    static let separator = dynamic(light: 0x12141A, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.08)
    /// Akzent für Text, Symbole und Links: Volt im Dunkeln, dunkleres Grün im Hellen (Kontrast ≥ 4,5 : 1 auf Weiß).
    static let accent = dynamic(light: 0x4A7A00, dark: 0xC6FF3D)
    /// Glas-Flächen (Leisten, schwebende Elemente) zusätzlich zu `.ultraThinMaterial`.
    static let glassTint = dynamic(light: 0xFFFFFF, dark: 0x13151A, lightAlpha: 0.72, darkAlpha: 0.62)
    /// Text und Symbole über Videos und Fotos – immer hell, unabhängig vom Modus.
    static let onMedia = Color.white
    static let onMediaMuted = Color.white.opacity(0.75)

    static let error = Color(hex: 0xFF4D6D)
    static let success = Color(hex: 0x3DDC97)
    static let warning = Color(hex: 0xFFB020)

    // MARK: Verläufe
    static let brandGradient = LinearGradient(colors: [volt, cyan], startPoint: .leading, endPoint: .trailing)
    static let heroGradient = LinearGradient(colors: [dynamic(light: 0xFFFFFF, dark: 0x10131A), background], startPoint: .top, endPoint: .bottom)

    static func scrimGradient(base: Color = .black) -> LinearGradient {
        LinearGradient(colors: [base.opacity(0), base.opacity(0.85)], startPoint: .top, endPoint: .bottom)
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0, green: Double((hex >> 8) & 0xFF) / 255.0, blue: Double(hex & 0xFF) / 255.0)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255.0, green: CGFloat((hex >> 8) & 0xFF) / 255.0, blue: CGFloat(hex & 0xFF) / 255.0, alpha: alpha)
    }
}
