import SwiftUI

/// Ridiverse-Markenfarben – "Electric Urban Mobility": tiefes Schwarz-Blau + Volt-Grün als
/// Signature-Akzent, Elektro-Cyan als zweiter Akzent. 1:1 gespiegelt von
/// core/theme/Color.kt (Android), damit beide Plattformen optisch gleich wirken, bis das
/// geplante App-weite Design-Update auf beiden Seiten gemeinsam aktualisiert wird.
enum AppColor {
    static let volt = Color(hex: 0xC6FF3D)
    static let voltDeep = Color(hex: 0x8FD400)
    static let cyan = Color(hex: 0x35E6E0)
    static let magenta = Color(hex: 0xFF3D7F)
    static let blueChip = Color(hex: 0x1D9BF0)
    static let gold = Color(hex: 0xFFD25A)
    static let orange = Color(hex: 0xFF8A1F)
    static let onGold = Color(hex: 0x2B1700)

    static let backgroundDark = Color(hex: 0x07080B)
    static let surfaceDark = Color(hex: 0x13151A)
    static let surfaceDarkAlt = Color(hex: 0x1B1E25)
    static let onDark = Color(hex: 0xF3F5F7)
    static let onDarkMuted = Color(hex: 0x9AA0AC)

    static let backgroundLight = Color(hex: 0xF6F7F9)
    static let surfaceLight = Color(hex: 0xFFFFFF)
    static let surfaceLightAlt = Color(hex: 0xEFF1F5)
    static let onLight = Color(hex: 0x12141A)
    static let onLightMuted = Color(hex: 0x5B616E)

    static let error = Color(hex: 0xFF4D6D)
    static let success = Color(hex: 0x3DDC97)
    static let warning = Color(hex: 0xFFB020)

    /// Text-/Icon-Farbe für Flächen auf dem Brand-Gradient (Buttons, Badges, Chips).
    static let onBrand = Color(hex: 0x06110A)

    static let brandGradient = LinearGradient(
        colors: [volt, cyan],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let heroGradientDark = LinearGradient(
        colors: [Color(hex: 0x10131A), backgroundDark],
        startPoint: .top,
        endPoint: .bottom
    )

    static func scrimGradient(base: Color = .black) -> LinearGradient {
        LinearGradient(
            colors: [base.opacity(0), base.opacity(0.85)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}
