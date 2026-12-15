import SwiftUI

/// Einführung beim ersten Start (neu, Dez. 2026): kurze Seiten mit Symbol, Überschrift und zwei, drei Stichpunkten zu den Hauptbereichen.
/// Überspringbar, mit Zurück-Knopf; Farben und Abstände aus dem Theme.
struct ExperienceTutorial: View {
    let done: () -> Void
    @State private var page = 0

    private struct Page { let icon: String; let title: String; let text: String; let points: [String] }

    private var pages: [Page] {[
        Page(icon: "hand.wave.fill", title: featureText("Willkommen bei RideVerse", "Welcome to RideVerse"),
             text: featureText("Die Community für Simson, Moped, E-Scooter, E-Bike und Bike. Kostenlos, ohne Werbung.", "The community for Simson, moped, e-scooter, e-bike and bike riders. Free, no ads."),
             points: [featureText("Zeige deine Fahrzeuge und Fahrten", "Show your vehicles and rides"), featureText("Finde Leute und Treffen in deiner Nähe", "Find people and meetups near you"), featureText("Fahre sicherer mit SOS und Warnungen", "Ride safer with SOS and warnings")]),
        Page(icon: "play.rectangle.fill", title: featureText("Dein Feed", "Your feed"),
             text: featureText("Videos, Bilder und Beiträge aus der Community.", "Videos, pictures and posts from the community."),
             points: [featureText("Mit dem +-Knopf erstellst du Videos, Bilder und Textbeiträge", "Use the + button to create videos, pictures and text posts"), featureText("Du siehst vor allem die Fahrzeugarten, die du gewählt hast", "You mostly see the vehicle types you chose"), featureText("Über die drei Punkte löschst, meldest oder blockierst du", "The three dots let you delete, report or block")]),
        Page(icon: "person.3.fill", title: featureText("Clubs und Treffen", "Clubs and meetups"),
             text: featureText("Finde Gleichgesinnte in deiner Stadt.", "Find like-minded riders in your city."),
             points: [featureText("Unter Profil → Clubs gründest du Clubs oder trittst bei", "Found or join clubs under Profile → Clubs"), featureText("Der Zweitaktkalender zeigt Simson-Treffen auf Liste und Karte", "The Zweitaktkalender shows Simson meetups on a list and map"), featureText("Mit Umkreis und Suche findest du Termine in deiner Nähe", "Use radius and search to find events near you")]),
        Page(icon: "wrench.and.screwdriver.fill", title: featureText("Garage und Reparatur", "Garage and repair"),
             text: featureText("Alles rund um dein Fahrzeug.", "Everything about your vehicle."),
             points: [featureText("Lege deine Fahrzeuge an, Fotos bleiben privat", "Add your vehicles, photos stay private"), featureText("Die KI hilft bei Fragen zu deinem Fahrzeug", "The AI helps with questions about your vehicle"), featureText("Im Bereich Reparatur findest du Hilfe bei Problemen", "The repair section helps you with problems")]),
        Page(icon: "cross.case.fill", title: featureText("Sicherheit bewusst einrichten", "Set up safety deliberately"),
             text: featureText("Normale Fahrten brauchen kein SOS. Wenn du es nutzen willst, richte es vor der Fahrt ein.", "Normal rides do not need SOS. If you want it, set it up before the ride."),
             points: [featureText("Notfallkontakte bestätigen und Berechtigungen prüfen", "Confirm emergency contacts and check permissions"), featureText("Sturzerkennung läuft nur während einer Fahrt", "Fall detection only runs during a ride"), featureText("SOS ersetzt keinen Notruf", "SOS does not replace an emergency call")]),
        Page(icon: "lock.shield.fill", title: featureText("Dein Konto, deine Daten", "Your account, your data"),
             text: featureText("Du behältst die Kontrolle.", "You stay in control."),
             points: [featureText("Unter Profil siehst du deine Geräte und kannst Daten exportieren", "Under Profile you see your devices and can export your data"), featureText("Chats sind Ende-zu-Ende-verschlüsselt", "Chats are end-to-end encrypted"), featureText("Du kannst dein Konto jederzeit löschen", "You can delete your account at any time")]),
    ]}

    var body: some View {
        let current = pages[page]
        VStack(alignment: .leading, spacing: RVSpacing.l) {
            HStack {
                Text("RideVerse").font(.headline)
                Spacer()
                Button(featureText("Überspringen", "Skip"), action: done).foregroundColor(AppColor.textSecondary)
            }
            ProgressView(value: Double(page + 1), total: Double(pages.count)).tint(AppColor.accent)
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    Image(systemName: current.icon).font(.system(size: 44)).foregroundColor(AppColor.accent)
                        .frame(width: 88, height: 88).background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
                    Text(current.title).font(.title2.bold())
                    Text(current.text).font(.body).foregroundColor(AppColor.textSecondary)
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        ForEach(current.points, id: \.self) { point in
                            HStack(alignment: .top, spacing: RVSpacing.m) {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(AppColor.accent)
                                Text(point).font(.body)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(page)
            }
            HStack {
                if page > 0 { Button(featureText("Zurück", "Back")) { withAnimation { page -= 1 } }.foregroundColor(AppColor.textSecondary) }
                Text("\(page + 1) / \(pages.count)").font(.caption).foregroundColor(AppColor.textSecondary).padding(.leading, page > 0 ? RVSpacing.m : 0)
                Spacer()
                Button(page == pages.count - 1 ? featureText("Los geht’s", "Let's go") : featureText("Weiter", "Next")) {
                    if page == pages.count - 1 { done() } else { withAnimation { page += 1 } }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(RVSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background)
        .foregroundColor(AppColor.textPrimary)
    }
}
