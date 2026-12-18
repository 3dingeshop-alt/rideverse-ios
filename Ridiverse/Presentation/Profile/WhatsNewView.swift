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
            Entry(icon: "map", title: featureText("Neue Karte", "New map"),
                  text: featureText("Freunde, Clubs und Ausfahrten auf einen Blick, mit privater Zone.", "Friends, clubs and rides at a glance, with a private zone.")),
            Entry(icon: "cross.case", title: featureText("SOS einfacher", "Simpler SOS"),
                  text: featureText("Ein Tipp löst aus. Kontakte per QR-Code, gegenseitig.", "One tap triggers. Link contacts by QR code, both ways.")),
            Entry(icon: "record.circle", title: featureText("Nur aufzeichnen", "Record only"),
                  text: featureText("Fahrt mit Strecke und Route speichern.", "Save distance and route of a ride.")),
            Entry(icon: "photo.on.rectangle.angled", title: featureText("Flyer und Profilbilder", "Flyers and profile cards"),
                  text: featureText("Flyer zum Treffen und Karten von deinem Profil, auch als Video vom iPhone.", "Event flyers and cards of your profile, also as video made on your iPhone.")),
            Entry(icon: "wand.and.stars", title: featureText("Profil-Animationen", "Profile animations"),
                  text: featureText("Animationen über deinem Profilrahmen.", "Animations on top of your profile frame.")),
            Entry(icon: "person.3", title: featureText("Clubs", "Clubs"),
                  text: featureText("Chat, Ausfahrten und teilbarer Link.", "Chat, rides and a shareable link.")),
            Entry(icon: "speedometer", title: featureText("Tempo-Sticker", "Speed stickers"),
                  text: featureText("Vier Ausführungen, frei verschiebbar.", "Four styles, drag them anywhere.")),
            Entry(icon: "fuelpump", title: featureText("Tankstellen", "Fuel stations"),
                  text: featureText("Preise wie an der Tafel, mit Empfehlung.", "Board-style prices with a recommendation.")),
            Entry(icon: "iphone.and.arrow.forward", title: featureText("Handy wechseln", "Switch phone"),
                  text: featureText("Fahrten und Einstellungen per Code mitnehmen.", "Move rides and settings with a code.")),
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
