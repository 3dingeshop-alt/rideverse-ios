import SwiftUI
import MapKit

/// Private Zone festlegen und wählen, wer den Standort während einer Fahrt sieht.
struct LiveShareSettingsView: View {
    @ObservedObject private var share = LiveShare.shared
    @State private var mapCenter: CLLocationCoordinate2D?
    @State private var radius = 500.0
    @State private var recenter = 0
    @State private var confirmEveryone = false
    @Environment(\.rvPageVisible) private var pageVisible

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                FeatureCard(title: featureText("Private Zone", "Private zone")) {
                    Text(featureText("Schiebe die Karte, bis dein Zuhause in der Mitte liegt. In der Zone wird nichts gesendet. Sie bleibt auf diesem iPhone; nur solange „Alle“ läuft, kennt sie auch unser Server.",
                                     "Move the map until your home is in the centre. Nothing is sent inside the zone. It stays on this iPhone; only while “Everyone” is on does our server know it too."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                    ZStack {
                        // Der Kreis folgt der Kartenmitte, damit man die Zone schon vor dem Festlegen sieht.
                        RVMapView(zoneCenter: mapCenter ?? share.zone, zoneRadius: radius, showsUser: pageVisible,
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
                    Toggle(isOn: Binding(get: { share.friends }, set: { share.set(friends: $0, club: share.club) })) {
                        label(featureText("Freunde", "Friends"), featureText("Live, bis 1000 km", "Live, up to 1000 km"))
                    }
                    if share.zone == nil {
                        Text(featureText("Für „Meine Clubs“ und „Alle“ brauchst du zuerst eine private Zone.", "“My clubs” and “Everyone” need a private zone first."))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    Toggle(isOn: Binding(get: { share.club }, set: { share.set(friends: share.friends, club: $0) })) {
                        label(featureText("Meine Clubs", "My clubs"), featureText("Live, nur Mitglieder, bis 1000 km", "Live, members only, up to 1000 km"))
                    }
                    .disabled(share.zone == nil)
                    everyoneRow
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
        .fullScreenCover(isPresented: $confirmEveryone) { EveryoneConfirmView() }
        .toast($share.message)
    }

    /// Kein Schalter: „Alle“ öffnet erst die Bestätigung und läuft dann befristet.
    @ViewBuilder private var everyoneRow: some View {
        if share.everyone {
            HStack {
                label(featureText("Alle", "Everyone"), featureText("Fremde sehen dich gerade ungefähr", "Strangers can currently see you approximately"))
                Spacer()
                Button(featureText("Ausschalten", "Turn off")) { share.stopEveryone() }
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error)
            }
        } else if FeatureSwitch.everyoneShare {
            let blocked = share.mayShareWithEveryone == false
            Button { confirmEveryone = true } label: {
                HStack {
                    label(featureText("Alle in Deutschland", "Everyone in Germany"),
                          blocked ? featureText("Für dein Konto nicht verfügbar", "Not available for your account") : featureText("Aus · ungefähr, höchstens 2 Stunden", "Off · approximate, 2 hours at most"))
                    Spacer()
                    Image(systemName: blocked ? "lock.fill" : "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(share.zone == nil || blocked)
            .opacity(share.zone == nil || blocked ? 0.5 : 1)
        }
    }

    private func label(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(subtitle).font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }
}
