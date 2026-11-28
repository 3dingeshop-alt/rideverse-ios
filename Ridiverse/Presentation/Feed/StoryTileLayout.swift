import SwiftUI

/// Reine Layout-Regeln der Kachel „Deine Story“ (Spiegel zu Android `StoryTileLayout.kt`).
/// Beide Plattformen nutzen denselben Höchstanteil der Bildschirmbreite.
enum StoryTileLayout {
    /// Anteil der Bildschirmbreite, den die Kachel höchstens belegen darf (Android: `STORY_TILE_MAX_SCREEN_FRACTION`).
    static let maxScreenFraction: CGFloat = 0.24
    /// Mindestbreite der Kachel (Android: `RVSpacing.xxxl * 2`).
    static let minTileWidth: CGFloat = RVSpacing.xxxl * 2

    /// Höchstbreite der Kachel bei gegebener Bildschirmbreite; nie kleiner als die Mindestbreite.
    static func maxTileWidth(screenWidth: CGFloat) -> CGFloat {
        max(minTileWidth, screenWidth * maxScreenFraction)
    }

    /// Breite, die dem Beschriftungstext bleibt (Kachelbreite ohne seitlichen Innenabstand).
    static func labelMaxWidth(tileMaxWidth: CGFloat, horizontalPadding: CGFloat) -> CGFloat {
        max(0, tileMaxWidth - 2 * horizontalPadding)
    }
}
