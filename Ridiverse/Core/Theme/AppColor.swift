import SwiftUI
import UIKit

/// Rideverse V2: Farben abhängig von der gewählten Farbwelt (`RVPalette`: Nightfall, Sommer, Herbst, Winter).
/// Flächen- und Textfarben sind **dynamisch** (Hell/Dunkel) und folgen der Einstellung „Darstellung“.
/// Android spiegelt dieselben Namen und Werte in `core/theme/RideverseColors.kt` und `RvPalette.kt`.
enum AppColor {
    // MARK: Marke V2 (folgt der Farbwelt, in Hell und Dunkel gleich)
    static var pulse: Color { Color(hex: RVPalette.current.brand) }
    static var pulseDeep: Color { Color(hex: RVPalette.current.brandDeep) }
    /// Endpunkt des Markenverlaufs.
    static var pulseEnd: Color { Color(hex: RVPalette.current.brandEnd) }
    /// Zweiter Akzent der Farbwelt.
    static var secondary: Color { Color(hex: RVPalette.current.secondary) }
    static let heart = Color(hex: 0xFF4F8B)
    static let signal = Color(hex: 0xFF5C6C)
    /// Text/Icons auf Markenflächen (Buttons, Badges, Chips) – Kontrast ≥ 4,5 : 1 in jeder Farbwelt.
    static var onBrand: Color { Color(hex: RVPalette.current.onBrand) }

    // MARK: Legacy V1 – nicht für neue Bildschirme
    // Die Startanimation (`Presentation/Splash/*`) bleibt unverändert und nutzt `volt`/`cyan` direkt. Werte nie ändern.
    static let volt = Color(hex: 0xC6FF3D)
    static let voltDeep = Color(hex: 0x8FD400)
    static let cyan = Color(hex: 0x35E6E0)
    static let magenta = Color(hex: 0xFF3D7F)
    static let blueChip = Color(hex: 0x1D9BF0)
    static let verifiedGreen = Color(hex: 0x35D6A0)
    static let onVerifiedGreen = Color(hex: 0x07080B)
    static let gold = Color(hex: 0xFFD25A)
    static let orange = Color(hex: 0xFF8A1F)
    static let onGold = Color(hex: 0x2B1700)

    // MARK: Semantische Farben (dynamisch) – V15: echtes Schwarz als Grund, darauf Flächen in der Tönung der Farbwelt.
    // Bewusst berechnet statt `static let`, damit ein Wechsel der Farbwelt sofort wirkt.
    static let background = dynamic(light: 0xF2F2F7, dark: 0x000000)
    static var surface: Color { dynamic(light: 0xFFFFFF, dark: RVPalette.current.surfaceDark) }
    static var surfaceElevated: Color { dynamic(light: 0xFFFFFF, dark: RVPalette.current.surfaceElevatedDark) }
    /// Dritte Ebene: Menüs, Sheets, gedrückte Karten, Eingabefelder.
    static var surfaceRaised: Color { dynamic(light: 0xE9E9EE, dark: RVPalette.current.surfaceRaisedDark) }
    static let textPrimary = dynamic(light: 0x0B0B0F, dark: 0xFFFFFF)
    static let textSecondary = dynamic(light: 0x6C6C74, dark: 0x9C9CA4)
    static let separator = dynamic(light: 0x3C3C43, dark: 0x545458, lightAlpha: 0.18, darkAlpha: 0.45)
    /// Akzent für Text, Symbole und Links (Kontrast ≥ 4,5 : 1).
    static var accent: Color { dynamic(light: RVPalette.current.accentLight, dark: RVPalette.current.accentDark) }
    /// Dezente Akzentfläche (ausgewählte Zeile, Tab-Indikator).
    static var accentSoft: Color { dynamic(light: RVPalette.current.brand, dark: RVPalette.current.brand, lightAlpha: 0.14, darkAlpha: 0.18) }
    /// Farbe des weichen Leuchtens im Hintergrund.
    static var glow: Color { Color(hex: RVPalette.current.brand) }
    /// Durchscheinende Fläche (Karten, Leisten, Sheets) und ihre feine Randlinie – zusätzlich zu `.ultraThinMaterial`.
    /// V3: Karten und Gruppen sind satte Flächen (klarer, ruhiger, schneller als Weichzeichnung).
    static var glass: Color { dynamic(light: 0xFFFFFF, dark: RVPalette.current.surfaceElevatedDark) }
    static let glassBorder = dynamic(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.09)
    /// Schwebende Leisten (Tab-Leiste, Eingabeleiste) – leicht durchscheinend über Weichzeichnung.
    static var glassTint: Color { dynamic(light: 0xFFFFFF, dark: RVPalette.current.surfaceDark, lightAlpha: 0.82, darkAlpha: 0.78) }
    /// Text und Symbole über Videos und Fotos – immer hell, unabhängig vom Modus.
    static let onMedia = Color.white
    static let onMediaMuted = Color.white.opacity(0.75)

    static let error = signal
    static let success = Color(hex: 0x35D6A0)
    static let warning = Color(hex: 0xFFB84D)

    // MARK: Verläufe
    static var brandGradient: LinearGradient { LinearGradient(colors: [pulse, pulseEnd], startPoint: .leading, endPoint: .trailing) }
    static let signalGradient = LinearGradient(colors: [Color(hex: 0xFF7A86), signal], startPoint: .top, endPoint: .bottom)
    static var heroGradient: LinearGradient { LinearGradient(colors: [dynamic(light: 0xFFFFFF, dark: RVPalette.current.surfaceElevatedDark), background], startPoint: .top, endPoint: .bottom) }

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
