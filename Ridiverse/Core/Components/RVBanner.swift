import SwiftUI

/// Profilbanner mit fester Höhe. Das Bild wird komplett gezeigt (`scaledToFit`, kein Zuschnitt/Zoom wie früher mit
/// `scaledToFill`); ein verschwommenes, randfüllendes Doppel desselben Bilds läuft dahinter (wie bei TikTok/Spotify),
/// damit auch unter die Dynamic Island hinein nie eine Farbfläche sichtbar wird, egal welches Seitenverhältnis das
/// Originalbild hat.
struct RVBannerImage: View {
    let url: URL
    let height: CGFloat

    var body: some View {
        // Die Größe kommt NUR von dieser leeren Fläche, die Bilder liegen als Overlay darauf. Vorher bestimmte das
        // randfüllende (`scaledToFill`) Bild die Breite mit: ein sehr breites Banner machte die ganze Profilseite
        // breiter als den Bildschirm (Raster und Reiter links/rechts abgeschnitten).
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay {
                ZStack {
                    CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill().blur(radius: 26, opaque: true).overlay(Color.black.opacity(0.25))
                                // Einmal fertig gerechnet: Die Profil-Animation darüber löst sonst je Bild eine neue Weichzeichnung aus.
                                .drawingGroup()
                        } else {
                            AppColor.surface
                        }
                    }
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() } else { Color.clear }
                    }
                    .rvEdgeFeather()
                }
            }
            .clipped()
            // .clipped() begrenzt nur das Bild, nicht die Tippfläche.
            .contentShape(Rectangle())
    }
}

/// Platzhalter, solange noch kein Banner gesetzt ist: dezenter Farbverlauf mit Hinweis statt einer leeren grauen Fläche.
struct RVBannerPlaceholder: View {
    let height: CGFloat
    var showsHint = true

    var body: some View {
        ZStack {
            AppColor.surface
            AppColor.brandGradient.opacity(0.22)
            if showsHint {
                Label(featureText("Banner gestalten", "Design your banner"), systemImage: "photo.badge.plus")
                    .font(.footnote.weight(.medium)).foregroundColor(AppColor.textSecondary)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

extension View {
    /// Weicher, „verschwommener” Übergang am unteren Rand des Banners in den Hintergrund.
    func rvBannerFade() -> some View {
        mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    /// Blendet alle vier Ränder des scharfen Vordergrundbilds weich aus, damit der Übergang zum verschwommenen
    /// Hintergrund dahinter keine harte Kante zeigt (passiert immer dann, wenn das Bild nicht exakt zum
    /// Bannerformat passt und `scaledToFit` Ränder frei lässt).
    func rvEdgeFeather() -> some View {
        mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06), .init(color: .black, location: 0.94), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
    }
}
