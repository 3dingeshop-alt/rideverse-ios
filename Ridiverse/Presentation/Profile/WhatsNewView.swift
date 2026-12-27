import SwiftUI

/// „Neuerungen“ im eigenen Profil: kurze Liste dessen, was die aktuelle Version neu kann.
struct WhatsNewView: View {
    private struct Entry: Identifiable {
        let icon: String
        let title: String
        let text: String
        var id: String { title }
    }

    private var coffeeEntry: Entry {
        Entry(icon: "cup.and.saucer", title: featureText("Kaffee ausgeben", "Buy us a coffee"),
                  text: featureText("Unterstütze RideVerse mit einem kleinen, mittleren oder großen Kaffee. Freiwillig und ohne Abo.", "Support RideVerse with a small, medium or large coffee. Voluntary, no subscription."))
    }

    private var entries: [Entry] {
        (CoffeeStore.isReleased ? [coffeeEntry] : []) + [
            Entry(icon: "dot.radiowaves.left.and.right", title: featureText("Funk", "Voice chat"),
                  text: featureText("Sprich in deiner Gruppe, auch bei ausgeschaltetem Bildschirm.", "Talk within your group, even with the screen off.")),
            Entry(icon: "person.3", title: featureText("Gruppenfahrt", "Group ride"),
                  text: featureText("Starte in der Gruppe eine Fahrt: Wer mitfährt, sieht die anderen auf der Karte und kann funken.", "Start a ride in your group: everyone who joins sees the others on the map and can use voice chat.")),
            Entry(icon: "arrow.triangle.turn.up.right.diamond", title: "Navi",
                  text: featureText("Unter „Karte“: Ziel wählen und auf Wunsch die Landstraße meiden.", "Under “Map”: pick a destination and avoid main roads if you like.")),
            Entry(icon: "fuelpump", title: featureText("Spritpreis-Widget", "Fuel price widget"),
                  text: featureText("Die günstigsten Tankstellen in der Nähe direkt auf dem Startbildschirm.", "The cheapest fuel stations nearby, right on your Home Screen.")),
            Entry(icon: "bolt.car", title: featureText("E-Ladesäulen", "Charging stations"),
                  text: featureText("Neben Tankstellen zeigt die Karte Ladesäulen mit Leistung und Stecker.", "Besides fuel stations, the map shows chargers with power and plug type.")),
            Entry(icon: "point.topleft.down.curvedto.point.bottomright.up", title: featureText("Fahrt-Rückblick", "Ride recap"),
                  text: featureText("Teile Strecke und Dauer deiner Fahrt als Karte.", "Share the distance and duration of your ride as a card.")),
            Entry(icon: "hand.tap", title: featureText("Schnellaktionen", "Quick actions"),
                  text: featureText("App-Symbol lange drücken: SOS, Kamera, Navi oder Tanken.", "Press and hold the app icon: SOS, camera, navigation or fuel.")),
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
