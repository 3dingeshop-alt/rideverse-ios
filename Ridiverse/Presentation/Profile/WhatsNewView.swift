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
            Entry(icon: "person.3", title: "Clubs",
                  text: featureText("Clubs gründen und beitreten – mit Logo, Titelbild, Beiträgen, Garage, Galerie und Mitgliedern.",
                                    "Found and join clubs – with logo, cover, posts, garage, gallery and members.")),
            Entry(icon: "flag.checkered", title: featureText("Zweitakt-Treffen", "Two-stroke events"),
                  text: featureText("Treffen auf Karte und Liste, Suche nach Ort, Termin in den Kalender übernehmen.",
                                    "Events on map and list, search by place, add to your calendar.")),
            Entry(icon: "video", title: featureText("Videos zum Treffen", "Event videos"),
                  text: featureText("Reiche dein Video bei einem Treffen ein. Nach der Prüfung ist es dort zu sehen.",
                                    "Submit your video to an event. It appears there after review.")),
            Entry(icon: "waveform", title: featureText("Sounds verwenden", "Reuse sounds"),
                  text: featureText("Den Ton eines freigegebenen Videos für dein eigenes nutzen.", "Use the sound of a shared video in your own.")),
            Entry(icon: "slider.horizontal.3", title: featureText("Ton abmischen", "Mix audio"),
                  text: featureText("Mikrofon an oder aus und getrennte Lautstärke für Mikrofon und Sound.", "Microphone on or off, with separate volume for microphone and sound.")),
            Entry(icon: "timer", title: featureText("2-Minuten-Videos", "2 minute videos"),
                  text: featureText("In der Kamera siehst du jetzt, wie du längere Videos freischaltest.", "The camera now shows how to unlock longer videos.")),
            Entry(icon: "paintpalette", title: featureText("Eigene Farbwelt", "Your own color"),
                  text: featureText("Unter Menü → Darstellung.", "Under Menu → Appearance.")),
            Entry(icon: "checkmark.seal", title: featureText("Kontostatus", "Account status"),
                  text: featureText("Sieh, wie dein Konto steht, und beantrage bei Bedarf eine Prüfung.", "See where your account stands and ask for a review if needed.")),
            Entry(icon: "lock.shield", title: featureText("Konto", "Account"),
                  text: featureText("Passwort ändern, Geräte abmelden und deine Daten exportieren.", "Change your password, sign out devices and export your data.")),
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
