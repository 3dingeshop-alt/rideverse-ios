import SwiftUI

/// „Neuerungen“ im eigenen Profil: kurze Liste dessen, was die aktuelle Version neu kann.
struct WhatsNewView: View {
    private struct Entry: Identifiable {
        let icon: String
        let title: String
        let text: String
        var id: String { title }
    }

    private var entries: [Entry] {
        [
            Entry(icon: "magnifyingglass", title: featureText("Neue Suche", "New search"),
                  text: featureText("Verlauf, Vorschläge und Reiter für Videos und Nutzer.", "History, suggestions and tabs for videos and users.")),
            Entry(icon: "photo.on.rectangle.angled", title: featureText("Fotos zum Wischen", "Swipeable photos"),
                  text: featureText("Bis zu zehn Fotos je Beitrag, auf Wunsch mit Sound.", "Up to ten photos per post, with sound if you like.")),
            Entry(icon: "lock", title: featureText("Nur ich", "Only me"),
                  text: featureText("Beiträge, die auf deinem iPhone bleiben.", "Posts that stay on your iPhone.")),
            Entry(icon: "square.and.arrow.up", title: featureText("Veröffentlichen neu", "New publish screen"),
                  text: featureText("Aufgeräumt, mit Sichtbarkeit und Entwürfen.", "Tidied up, with visibility and drafts.")),
            Entry(icon: "location", title: featureText("Standort für Freunde", "Location for friends"),
                  text: featureText("Geht jetzt auch ohne private Zone.", "Now works without a private zone.")),
            Entry(icon: "calendar", title: featureText("Treffen-Fotos", "Event photos"),
                  text: featureText("Antippen und groß ansehen.", "Tap to view large.")),
            Entry(icon: "speedometer", title: featureText("Tempo-Sticker", "Speed stickers"),
                  text: featureText("Schon in der Kamera verschiebbar.", "Movable right in the camera.")),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RVSectionHeader(title: SplashView.versionLabel)
                RVGroup {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: RVSpacing.m) {
                            Image(systemName: entry.icon).foregroundColor(AppColor.accent).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                                Text(entry.text).font(.footnote).foregroundColor(AppColor.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(RVSpacing.m)
                        if entry.id != entries.last?.id { RVDivider() }
                    }
                }
            }
            .padding(.bottom, RVSpacing.xxl)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Neuerungen", "What's new"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
