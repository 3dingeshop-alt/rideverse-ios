import SwiftUI
import MapKit

/// Private Zone festlegen und wählen, wer den Standort während einer Fahrt sieht.
struct LiveShareSettingsView: View {
    @ObservedObject private var share = LiveShare.shared
    @State private var mapCenter: CLLocationCoordinate2D?
    @State private var radius = 500.0
    @State private var recenter = 0
    @State private var confirmEveryone = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                FeatureCard(title: featureText("Private Zone", "Private zone")) {
                    Text(featureText("Schiebe die Karte, bis dein Zuhause in der Mitte liegt. In der Zone wird nichts gesendet. Sie bleibt nur auf diesem iPhone.",
                                     "Move the map until your home is in the centre. Nothing is sent inside the zone. It stays on this iPhone only."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                    ZStack {
                        // Der Kreis folgt der Kartenmitte, damit man die Zone schon vor dem Festlegen sieht.
                        RVMapView(zoneCenter: mapCenter ?? share.zone, zoneRadius: radius, showsUser: true,
                                  recenterToken: recenter, center: share.zone, onCenterChange: { mapCenter = $0 })
                        Image(systemName: "plus").font(.title2.weight(.bold)).foregroundColor(AppColor.accent).allowsHitTesting(false)
                    }
                    .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: RVRadius.m))
                    HStack {
                        Button { recenter += 1 } label: { Label(featureText("Zu mir", "My location"), systemImage: "location") }.font(.subheadline)
                        Spacer()
                        Text(String(format: "%.0f m", radius)).font(.subheadline.monospacedDigit())
                    }
                    Slider(value: $radius, in: 100...2000, step: 50).tint(AppColor.accent)
                        .onChange(of: radius) { value in if let zone = share.zone { share.setZone(zone, radius: value) } }
                    Button(share.zone == nil ? featureText("Zone hier festlegen", "Set zone here") : featureText("Zone hierher verschieben", "Move zone here")) {
                        if let mapCenter { share.setZone(mapCenter, radius: radius); RVHaptic.light() }
                    }.buttonStyle(SafetyPrimaryStyle()).disabled(mapCenter == nil)
                }
                FeatureCard(title: featureText("Wer sieht dich beim Fahren?", "Who sees you while riding?")) {
                    Toggle(isOn: Binding(get: { share.friends }, set: { share.set(friends: $0, club: share.club, everyone: share.everyone) })) {
                        label(featureText("Freunde", "Friends"), featureText("Live, nur bestätigte Freunde", "Live, confirmed friends only"))
                    }
                    if share.zone == nil {
                        Text(featureText("Für „Meine Clubs“ und „Alle“ brauchst du zuerst eine private Zone.", "“My clubs” and “Everyone” need a private zone first."))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    Toggle(isOn: Binding(get: { share.club }, set: { share.set(friends: share.friends, club: $0, everyone: share.everyone) })) {
                        label(featureText("Meine Clubs", "My clubs"), featureText("Live, nur Mitglieder", "Live, members only"))
                    }
                    .disabled(share.zone == nil)
                    Toggle(isOn: Binding(get: { share.everyone }, set: { value in
                        if value { confirmEveryone = true } else { share.set(friends: share.friends, club: share.club, everyone: false) }
                    })) {
                        label(featureText("Alle", "Everyone"), featureText("Verzögert und unregelmäßig, erst ab 18", "Delayed and irregular, 18+ only"))
                    }
                    .disabled(share.zone == nil)
                }
                .tint(AppColor.accent)
                if share.needsAlways {
                    VStack(alignment: .leading, spacing: RVSpacing.s) {
                        Text(featureText("Damit das im Hintergrund klappt, braucht RideVerse „Standort: Immer“.", "To work in the background RideVerse needs “Location: Always”."))
                            .font(.footnote).foregroundColor(AppColor.warning)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link(featureText("Einstellungen öffnen", "Open settings"), destination: url).font(.subheadline.weight(.semibold))
                        }
                    }.rvCard()
                }
                Text(featureText("Die App erkennt Fahrten an Tempo und Bewegung. Auto, Moped, Bus oder Bahn kann das iPhone nicht sicher unterscheiden, und der Start kommt etwas verzögert. Wird die App ganz beendet, startet sie erst nach einem größeren Ortswechsel wieder.",
                                 "The app detects rides from speed and movement. The iPhone cannot reliably tell car, moped, bus or train apart, and it starts slightly delayed. If you close the app completely it resumes after a larger change of location."))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Standort beim Fahren", "Location while riding")).navigationBarTitleDisplayMode(.inline)
        .onAppear { share.restore(); radius = share.zoneRadius; recenter += 1 }
        .alert(featureText("Wirklich für alle sichtbar?", "Really visible to everyone?"), isPresented: $confirmEveryone) {
            Button(featureText("Für alle sichtbar machen", "Make me visible to everyone"), role: .destructive) {
                share.set(friends: share.friends, club: share.club, everyone: true)
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Sobald du deine private Zone verlässt, können fremde Personen in RideVerse in deiner Umgebung sehen, wo du unterwegs warst – mit Name und Profilbild, einige Minuten verzögert.",
                             "As soon as you leave your private zone, strangers in RideVerse nearby can see where you have been – with your name and profile picture, a few minutes delayed."))
        }
        .toast($share.message)
    }

    private func label(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(subtitle).font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }
}
