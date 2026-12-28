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
            Entry(icon: "camera", title: featureText("Kamera", "Camera"),
                  text: featureText("Neu gebaut: antippen macht den Hintergrund weich, dazu Zoom, Filter und Aufnahme in Teilen.", "Rebuilt: tap to soften the background, plus zoom, filters and recording in parts.")),
            Entry(icon: "scissors", title: featureText("Videoschnitt", "Video editor"),
                  text: featureText("Clips auf der Zeitleiste kürzen, teilen und ordnen, mit Text, Ton und eigener Stimme.", "Trim, split and arrange clips on the timeline, with text, sound and your own voice.")),
            Entry(icon: "heart", title: featureText("Stories", "Stories"),
                  text: featureText("Sieh, wer deine Story angesehen hat und wem sie gefällt.", "See who viewed your story and who liked it.")),
            Entry(icon: "calendar", title: featureText("Zweitaktkalender", "Two-stroke calendar"),
                  text: featureText("Größere Bilder und das Wetter direkt am Termin.", "Bigger pictures and the weather right at the event.")),
            Entry(icon: "figure.fall", title: featureText("Sturzerkennung", "Fall detection"),
                  text: featureText("Liegt jetzt mit Sturztest unter „SOS einrichten“ und zeigt, was noch fehlt.", "Now under “Set up SOS” with a fall test, showing what is still missing.")),
            Entry(icon: "sparkles", title: featureText("KI-Chat", "AI chat"),
                  text: featureText("Frag nach Technik, Problemen und Umbauten an deinem Fahrzeug.", "Ask about technology, problems and modifications of your vehicle.")),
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
