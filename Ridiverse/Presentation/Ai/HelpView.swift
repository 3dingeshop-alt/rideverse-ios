import SwiftUI

/// „Hilfe & Über RideVerse“: erklärt die App, verlinkt die Rechtstexte und führt (bewusst unauffällig, weiter unten) zum
/// wöchentlichen Vorschlag. Gleiche Inhalte und Reihenfolge wie Android `HelpScreen`.
struct HelpView: View {
    @Environment(\.openURL) private var openURL
    /// V3: Rechtstexte über die Hauptdomain (cellystudio.de) statt über die technische Firebase-Adresse.
    private let legalRoot = "https://cellystudio.de/rideverse"

    private var topics: [(String, String)] {
        [
            (featureText("Feed", "Feed"), featureText("Kurze Videos und Beiträge von Fahrerinnen und Fahrern. Likes und Kommentare, Folgen und Chat-Anfragen.", "Short videos and posts from riders. Likes, comments, follows and chat requests.")),
            (featureText("Garage", "Garage"), featureText("Deine Fahrzeuge mit Foto und Daten an einem Ort.", "Your vehicles with photos and details in one place.")),
            (featureText("Reparatur & KI", "Repair & AI"), featureText("Fehlercodes nachschlagen, Probleme beschreiben und den KI-Assistenten fragen. Mit Plus auch per Foto.", "Look up error codes, describe problems and ask the AI assistant. With Plus also by photo.")),
            (featureText("SOS & Sturzerkennung", "SOS & fall detection"), featureText("Bei einem Sturz oder per SOS-Knopf läuft ein Countdown. Ohne Entwarnung bekommen deine Kontakte eine Nachricht mit deinem Standort. Du entscheidest, wer Kontakt ist.", "After a fall or via the SOS button a countdown runs. Without an all-clear your contacts get a message with your location. You decide who is a contact.")),
            (featureText("Karte", "Map"), featureText("Freunde-Karte, Tankstellen und Ladestationen. Nur im Stand bedienbar.", "Friends map, fuel and charging stations. Only usable while stationary.")),
            (featureText("Nachrichten", "Messages"), featureText("Chats mit anderen Fahrerinnen und Fahrern nach Anfrage.", "Chats with other riders on request.")),
            (featureText("Plus", "Plus"), featureText("Plus kann man nicht kaufen – es gibt es nur noch als Prämie (z. B. Vorschlag der Woche). Es schaltet mehr KI-Nachrichten, Bilddiagnose per Foto und längere Videos frei. Werbung gibt es in RideVerse generell nicht.", "Plus can't be bought – it's only earned as a reward (e.g. suggestion of the week). It unlocks more AI messages, image diagnosis by photo and longer videos. RideVerse shows no ads at all.")),
        ]
    }

    private func open(_ path: String) { if let url = URL(string: "\(legalRoot)/\(path)") { openURL(url) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                RVSectionHeader(title: featureText("RideVerse erklärt", "RideVerse explained"))
                RVGroup {
                    ForEach(Array(topics.enumerated()), id: \.offset) { index, topic in
                        if index > 0 { RVDivider() }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(topic.0).font(.headline).foregroundColor(AppColor.textPrimary)
                            Text(topic.1).font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    }
                }
                RVSectionHeader(title: featureText("Rechtliches", "Legal"))
                RVGroup {
                    Button { open("nutzungsbedingungen") } label: { RVListRow(icon: "doc.text", title: featureText("Nutzungsbedingungen", "Terms of use")) }.buttonStyle(.plain)
                    RVDivider()
                    Button { open("datenschutz") } label: { RVListRow(icon: "hand.raised", title: featureText("Datenschutzerklärung", "Privacy policy")) }.buttonStyle(.plain)
                    RVDivider()
                    Button { open("impressum") } label: { RVListRow(icon: "doc.text", title: featureText("Impressum", "Imprint")) }.buttonStyle(.plain)
                }
                RVSectionHeader(title: featureText("Mitmachen", "Get involved"))
                RVGroup {
                    NavigationLink { AiWishView() } label: {
                        RVListRow(icon: "lightbulb", title: featureText("Vorschlag der Woche", "Suggestion of the week"), subtitle: featureText("Einmal pro Woche Idee oder Fehler genau beschreiben – hilfreiche Beiträge belohnen wir mit Plus auf Zeit", "Once a week describe an idea or bug in detail – helpful contributions earn time-limited Plus"))
                    }.buttonStyle(.plain)
                }
                .padding(.bottom, RVSpacing.xxl)
            }
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Hilfe & Über RideVerse", "Help & about RideVerse"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
