import SwiftUI

/// Profilbanner mit fester Höhe. Das Bild füllt per `overlay`, damit sein Seitenverhältnis die Breite des Layouts nie
/// über den Bildschirm hinaus aufbläht (sonst rutscht das ganze Profil nach links und wird abgeschnitten).
struct RVBannerImage: View {
    let url: URL
    let height: CGFloat

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surface }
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
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}
