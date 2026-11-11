import SwiftUI

/// Farben der Start-Illustration (Nachtfahrt mit Simson S51). Bewusst eine eigene, geschlossene
/// Palette: Die Illustration ist ein Bild, kein UI – Markenfarben kommen weiterhin aus `AppColor`.
/// Werte identisch zu Android (`SplashPalette.kt`).
enum SplashPalette {
    /// Splash bleibt in beiden Modi dunkel, daher fester Dunkelwert statt `AppColor.background`.
    static let background = Color(hex: 0x07080B)

    // Himmel und Landschaft
    static let skyTop = Color(hex: 0x04050A)
    static let skyMid = Color(hex: 0x080D1A)
    static let skyHorizon = Color(hex: 0x10283A)
    static let mountainFar = Color(hex: 0x0F1D31)
    static let mountainRim = Color(hex: 0x2E5672)
    static let hillNear = Color(hex: 0x070C15)
    static let windowWarm = Color(hex: 0xFFD27A)
    static let lampWarm = Color(hex: 0xFFC56B)
    static let moon = Color(hex: 0xEAF2FF)
    static let moonShade = Color(hex: 0xB9C7DD)

    // Straße
    static let asphaltFar = Color(hex: 0x151C27)
    static let asphaltNear = Color(hex: 0x0A0D13)
    static let roadMarking = Color(hex: 0xE9EEF5)
    static let postWhite = Color(hex: 0xDFE5EC)
    static let lampPole = Color(hex: 0x232C3A)

    // Moped
    static let body = Color(hex: 0xF07A1C)
    static let bodyLight = Color(hex: 0xFFAA55)
    static let bodyDark = Color(hex: 0x9A4208)
    static let chrome = Color(hex: 0xE1E7EE)
    static let chromeMid = Color(hex: 0xA9B2BE)
    static let chromeDark = Color(hex: 0x596270)
    static let tire = Color(hex: 0x111318)
    static let tireEdge = Color(hex: 0x30353E)
    static let wheelWell = Color(hex: 0x0A0C10)
    static let seat = Color(hex: 0x17191E)
    static let seatLight = Color(hex: 0x343944)
    static let rubber = Color(hex: 0x1B1D22)
    static let engine = Color(hex: 0x666E7B)
    static let engineLight = Color(hex: 0x98A1AE)
    static let engineDark = Color(hex: 0x31363F)
    static let headlight = Color(hex: 0xFFF3B8)
    static let flare = Color(hex: 0xDFFBFF)
    static let tailLight = Color(hex: 0xFF3347)
    static let smoke = Color(hex: 0xAEB9CC)

    // Fahrer
    static let jacket = Color(hex: 0x1D2740)
    static let jacketLight = Color(hex: 0x33416A)
    static let trousers = Color(hex: 0x131824)
    static let boot = Color(hex: 0x090B0F)
    static let helmet = Color(hex: 0xF3F0E4)
    static let helmetShade = Color(hex: 0xBDB9A8)
    static let visor = Color(hex: 0x0B0F16)
}
