import SwiftUI
import UIKit

/// Rideverse V2 „Nightfall“: tiefes Blauschwarz, Pulse-Violett als Signatur, Sky-Blau als zweiter Akzent,
/// Signal-Rot für SOS und Fehler. Flächen- und Textfarben sind **dynamisch** (Hell/Dunkel) und folgen der
/// Einstellung „Darstellung“. Android spiegelt dieselben Namen und Werte in `core/theme/Color.kt` und `RideverseColors.kt`.
enum AppColor {
    // MARK: Marke V2 (in beiden Modi gleich, für Flächen/Füllungen)
    static let pulse = Color(hex: 0x6F60F7)
    static let pulseDeep = Color(hex: 0x5646E0)
    static let sky = Color(hex: 0x3FB6FF)
    static let aurora = Color(hex: 0x4F8CFF)
    static let heart = Color(hex: 0xFF4F8B)
    static let signal = Color(hex: 0xFF5C6C)
    /// Text/Icons auf Pulse-Flächen (Buttons, Badges, Chips). Weiß: Kontrast ≥ 4,5 : 1 auf `pulse`.
    static let onBrand = Color.white

    // MARK: Legacy V1 – nicht für neue Bildschirme
    // Die Startanimation (`Presentation/Splash/*`) bleibt unverändert und nutzt `volt`/`cyan` direkt. Werte nie ändern.
    static let volt = Color(hex: 0xC6FF3D)
    static let voltDeep = Color(hex: 0x8FD400)
    static let cyan = Color(hex: 0x35E6E0)
    static let magenta = Color(hex: 0xFF3D7F)
    static let blueChip = Color(hex: 0x1D9BF0)
    static let gold = Color(hex: 0xFFD25A)
    static let orange = Color(hex: 0xFF8A1F)
    static let onGold = Color(hex: 0x2B1700)

    // MARK: Semantische Farben (dynamisch)
    static let background = dynamic(light: 0xF5F6FA, dark: 0x07080B)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x12141C)
    static let surfaceElevated = dynamic(light: 0xECEEF5, dark: 0x1B1E2A)
    /// Dritte Ebene: Menüs, Sheets, gedrückte Karten.
    static let surfaceRaised = dynamic(light: 0xE3E6F0, dark: 0x252938)
    static let textPrimary = dynamic(light: 0x111320, dark: 0xF4F5FA)
    static let textSecondary = dynamic(light: 0x586075, dark: 0x9AA0AC)
    static let separator = dynamic(light: 0x111320, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.07)
    /// Akzent für Text, Symbole und Links: helles Violett im Dunkeln, dunkleres im Hellen (Kontrast ≥ 4,5 : 1).
    static let accent = dynamic(light: 0x5846E0, dark: 0xA99DFF)
    /// Dezente Akzentfläche (ausgewählte Zeile, Tab-Indikator).
    static let accentSoft = dynamic(light: 0x6F60F7, dark: 0x6F60F7, lightAlpha: 0.12, darkAlpha: 0.18)
    /// Glas-Flächen (Leisten, schwebende Elemente) zusätzlich zu `.ultraThinMaterial`.
    static let glassTint = dynamic(light: 0xFFFFFF, dark: 0x12141C, lightAlpha: 0.78, darkAlpha: 0.72)
    /// Text und Symbole über Videos und Fotos – immer hell, unabhängig vom Modus.
    static let onMedia = Color.white
    static let onMediaMuted = Color.white.opacity(0.75)

    static let error = signal
    static let success = Color(hex: 0x35D6A0)
    static let warning = Color(hex: 0xFFB84D)

    // MARK: Verläufe
    static let brandGradient = LinearGradient(colors: [pulse, aurora], startPoint: .leading, endPoint: .trailing)
    static let signalGradient = LinearGradient(colors: [Color(hex: 0xFF7A86), signal], startPoint: .top, endPoint: .bottom)
    static let heroGradient = LinearGradient(colors: [dynamic(light: 0xFFFFFF, dark: 0x14172A), background], startPoint: .top, endPoint: .bottom)

    static func scrimGradient(base: Color = .black) -> LinearGradient {
        LinearGradient(colors: [base.opacity(0), base.opacity(0.85)], startPoint: .top, endPoint: .bottom)
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

/// V2-Bewegungssprache – gleiche Werte wie Android `RvMotion`.
enum RVMotion {
    static let quick: Double = 0.12
    static let short: Double = 0.20
    static let medium: Double = 0.32
    static var press: Animation { .spring(response: 0.28, dampingFraction: 0.62) }
    static var settle: Animation { .spring(response: 0.42, dampingFraction: 0.86) }
    static var fade: Animation { .easeOut(duration: short) }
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
