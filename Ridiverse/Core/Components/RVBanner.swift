import SwiftUI

/// Profilbanner mit fester Höhe. Das Bild wird komplett gezeigt (`scaledToFit`, kein Zuschnitt/Zoom wie früher mit
/// `scaledToFill`); der `overlay` hält die Breite des Layouts trotzdem im Rahmen (sonst rutscht das ganze Profil
/// nach links und wird abgeschnitten).
struct RVBannerImage: View {
    let url: URL
    let height: CGFloat

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    AppColor.surface
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() } else { Color.clear }
                    }
                }
            }
            .clipped()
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
                Label(featureText("Banner hinzufügen", "Add banner"), systemImage: "plus")
                    .font(.footnote.weight(.medium)).foregroundColor(AppColor.textSecondary)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

extension View {
    /// Weicher, „verschwommener“ Übergang am unteren Rand des Banners in den Hintergrund.
    func rvBannerFade() -> some View {
        mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}
