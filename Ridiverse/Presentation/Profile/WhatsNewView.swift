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
            Entry(icon: "trophy", title: featureText("Top der Woche", "Top of the week"),
                  text: featureText("Die beliebtesten Videos der Woche. Bist du dabei, machst du daraus ein Video für TikTok.", "The most liked videos of the week. If you are ranked, turn it into a video for TikTok.")),
            Entry(icon: "waveform", title: featureText("Aufnehmen mit Sound", "Record with sound"),
                  text: featureText("Mit gewähltem Sound bleibt das Mikrofon aus. Danach kannst du dein Video nachvertonen und jede Lautstärke einzeln regeln.", "With a sound selected, the microphone stays off. Afterwards you can add a voiceover and set each volume separately.")),
            Entry(icon: "video", title: featureText("Neue Kamera und Schnitt", "New camera and editing"),
                  text: featureText("Zoom, Countdown, Schnittleiste, farbiger Text und Video-Story direkt aus dem Editor.", "Zoom, countdown, trim bar, colored text and video stories right from the editor.")),
            Entry(icon: "number", title: featureText("Aktuelle Hashtags", "Current hashtags"),
                  text: featureText("Vorschläge aus dem, was gerade verwendet wird. Höchstens drei je Beitrag.", "Suggestions based on what is being used right now. Up to three per post.")),
            Entry(icon: "photo.on.rectangle", title: featureText("Banner-Studio", "Banner studio"),
                  text: featureText("Viele fertige Motive mit eigenem Schriftzug oder dein eigenes Foto.", "Lots of ready-made designs with your own slogan, or your own photo.")),
            Entry(icon: "sparkles", title: featureText("Profil-Animationen", "Profile animations"),
                  text: featureText("Neue Animationen für dein Profil.", "New animations for your profile.")),
            Entry(icon: "car.2", title: featureText("Garage", "Garage"),
                  text: featureText("Scharfes Fahrzeugfoto, Stunt-Scooter, Wochenziel, Abzeichen und Pflege-Erinnerungen.", "Sharp vehicle photo, stunt scooters, weekly goal, badges and care reminders.")),
            Entry(icon: "play.rectangle", title: featureText("Feed und Stories", "Feed and stories"),
                  text: featureText("Sofortige Reaktion, neue Story-Ansicht und „Seit deinem letzten Besuch“.", "Instant response, new story viewer and “Since your last visit”.")),
            Entry(icon: "calendar", title: featureText("Zweitakt und Clubs", "Two-stroke and clubs"),
                  text: featureText("„Meine Termine“ im Kalender, Clubs mit eigenem Bild und schnellerer Chat.", "“My events” in the calendar, club pictures and a faster chat.")),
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
