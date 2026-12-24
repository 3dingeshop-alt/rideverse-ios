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
            Entry(icon: "tag", title: featureText("Partner-Vorteile", "Partner perks"),
                  text: featureText("Angebote unserer Partner unter „Vorteile“, als Anzeige gekennzeichnet. In der App wird nichts gekauft.", "Offers from our partners under “Deals”, marked as ads. Nothing is bought inside the app.")),
            Entry(icon: "dot.radiowaves.left.and.right", title: featureText("Funk", "Voice chat"),
                  text: featureText("Sprich in deiner Gruppe, auch bei ausgeschaltetem Bildschirm.", "Talk within your group, even with the screen off.")),
            Entry(icon: "person.3", title: featureText("Gruppenfahrt", "Group ride"),
                  text: featureText("Starte in der Gruppe eine Fahrt: Wer mitfährt, sieht die anderen auf der Karte und kann funken.", "Start a ride in your group: everyone who joins sees the others on the map and can use voice chat.")),
            Entry(icon: "bolt.car", title: featureText("E-Ladesäulen", "Charging stations"),
                  text: featureText("Neben Tankstellen zeigt die Karte Ladesäulen mit Leistung und Stecker.", "Besides fuel stations, the map shows chargers with power and plug type.")),
            Entry(icon: "point.topleft.down.curvedto.point.bottomright.up", title: featureText("Fahrt-Rückblick", "Ride recap"),
                  text: featureText("Teile Strecke und Dauer deiner Fahrt als Karte.", "Share the distance and duration of your ride as a card.")),
            Entry(icon: "gift", title: featureText("Dein 2026", "Your 2026"),
                  text: featureText("Dein Jahresrückblick zum Teilen.", "Your year in review, ready to share.")),
            Entry(icon: "drop", title: featureText("Gemischrechner", "Fuel mix calculator"),
                  text: featureText("Öl für Zweitakter berechnen, auch ohne Netz.", "Work out two-stroke oil, even offline.")),
            Entry(icon: "parkingsign.circle", title: featureText("Wo steht mein Fahrzeug", "Where did I park"),
                  text: featureText("Parkplatz merken. Er bleibt nur auf deinem Handy.", "Save your parking spot. It stays on your phone only.")),
            Entry(icon: "hand.tap", title: featureText("Schnellaktionen", "Quick actions"),
                  text: featureText("App-Symbol lange drücken: SOS, Kamera oder Karte.", "Press and hold the app icon: SOS, camera or map.")),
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
