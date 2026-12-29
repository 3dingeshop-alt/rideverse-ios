import SwiftUI
import MapKit
import CoreLocation
import FirebaseFunctions

/// Daten der Karte: Freunde (live), Club-Mitglieder, öffentliche Fahrer (verzögert) und Club-Ausfahrten.
@MainActor final class MapHomeModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var pins: [RVMapPin] = []
    @Published var located = false
    @Published var message: String?
    /// Seit wann keine neuen Daten mehr kommen; `nil` = aktuell.
    @Published private(set) var staleText: String?
    private var lastLoaded: Date?
    private let functions = Functions.functions(region: "europe-west3")
    private let manager = CLLocationManager()
    private var here: CLLocationCoordinate2D?

    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyHundredMeters }

    func locate() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: break
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.locate() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let value = locations.last else { return }
        Task { @MainActor in
            self.here = value.coordinate
            self.located = true
            await self.load()
        }
    }

    private func call(_ name: String, _ data: [String: Any] = [:]) async -> [String: Any]? {
        try? await functions.httpsCallable(name).call(data).data as? [String: Any]
    }

    private func coordinate(_ row: [String: Any]) -> CLLocationCoordinate2D? {
        guard let lat = (row["latitude"] as? NSNumber)?.doubleValue, let lon = (row["longitude"] as? NSNumber)?.doubleValue else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func clock(_ millis: Double) -> String {
        Date(timeIntervalSince1970: millis / 1000).formatted(date: .omitted, time: .shortened)
    }

    func load() async {
        var request: [String: Any] = [:]
        if let here { request = ["latitude": here.latitude, "longitude": here.longitude] }
        async let friendData = call("getFriendLocations", request)
        async let riderData = call("getMapRiders", request)
        async let rideData = call("listMyClubRides")
        let (friendAnswer, riderAnswer, rideAnswer) = await (friendData, riderData, rideData)
        // Karte inzwischen verlassen: abgebrochene Abfragen dürfen die Markierungen nicht leeren.
        guard !Task.isCancelled else { return }
        let friends = friendAnswer ?? [:], riders = riderAnswer ?? [:], rides = rideAnswer ?? [:]
        if let allowed = (riders["mayShareWithEveryone"] as? NSNumber)?.boolValue, LiveShare.shared.mayShareWithEveryone != allowed {
            LiveShare.shared.mayShareWithEveryone = allowed
        }
        if friendAnswer == nil && riderAnswer == nil && rideAnswer == nil {
            staleText = lastLoaded.map { featureText("Keine Verbindung · Stand ", "No connection · as of ") + $0.formatted(date: .omitted, time: .shortened) }
                ?? featureText("Fahrer und Ausfahrten nicht erreichbar", "Riders and rides cannot be reached")
        } else {
            lastLoaded = Date()
            if staleText != nil { staleText = nil }
        }
        // Netzaussetzer: Markierungen dieser Quelle behalten statt sie verschwinden zu lassen.
        let missing = [friendAnswer == nil ? "friend-" : nil, riderAnswer == nil ? "rider-" : nil, rideAnswer == nil ? "ride-" : nil].compactMap { $0 }
        var result = pins.filter { pin in missing.contains { pin.id.hasPrefix($0) } }
        var seen = Set<String>()
        for row in friends.featureRows("friends") {
            guard let point = coordinate(row) else { continue }
            seen.insert(row.featureString("uid"))
            result.append(RVMapPin(id: "friend-" + row.featureString("uid"), coordinate: point, title: "@" + row.featureString("username"),
                                   subtitle: featureText("Freund · ", "Friend · ") + clock(row.featureNumber("capturedAt")), symbol: "person.fill", tint: .systemGreen))
        }
        for row in riders.featureRows("riders") {
            guard let point = coordinate(row), !seen.contains(row.featureString("uid")) else { continue }
            let club = row.featureString("kind") == "club"
            result.append(RVMapPin(id: "rider-" + row.featureString("uid"), coordinate: point, title: "@" + row.featureString("username"),
                                   subtitle: (club ? "Club · " : featureText("ungefähr, verzögert · ", "approximate, delayed · ")) + clock(row.featureNumber("capturedAt")),
                                   symbol: club ? "person.3.fill" : "figure.outdoor.cycle", tint: club ? .systemPurple : .systemBlue))
        }
        for row in rides.featureRows("rides") {
            guard let point = coordinate(row) else { continue }
            let start = Date(timeIntervalSince1970: row.featureNumber("startsAt") / 1000).formatted(date: .abbreviated, time: .shortened)
            result.append(RVMapPin(id: "ride-" + row.featureString("id"), coordinate: point, title: row.featureString("title"),
                                   subtitle: row.featureString("clubName") + " · " + start, symbol: "flag.fill", tint: .systemOrange))
        }
        if pins != result { pins = result }
    }
}

/// Tab „Karte“: alles rund ums Unterwegssein an einem Ort.
struct MapHomeView: View {
    var isActive: Bool
    /// Steigt bei Push, Widget oder E-Mail-Hinweis: dann öffnet sich der SOS-Bildschirm.
    var sosRequest: Int
    @StateObject private var model = MapHomeModel()
    @ObservedObject private var share = LiveShare.shared
    @StateObject private var safety = SafetyViewModel()
    @ObservedObject private var ride = RideSafetyMonitor.shared
    @State private var recenter = 0
    /// false, solange ein anderer Bildschirm darüberliegt: Die Karte braucht dann keine Ortung.
    @State private var mapVisible = true
    @State private var showSOS = false
    @State private var showSetup = false
    @State private var handledRequest = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    RVMapView(pins: model.pins, zoneCenter: share.zone, zoneRadius: share.zone == nil ? 0 : share.zoneRadius,
                              showsUser: isActive && mapVisible, recenterToken: recenter, bottomInset: RVSpacing.xl + RVSpacing.s)
                        .ignoresSafeArea(edges: .top)
                        .onAppear { mapVisible = true }
                        .onDisappear { mapVisible = false }
                    VStack(spacing: RVSpacing.s) {
                        RVIconButton(icon: "location.fill", label: featureText("Zu meinem Standort", "Go to my location")) { model.locate(); recenter += 1 }
                        RVIconButton(icon: "arrow.clockwise", label: featureText("Aktualisieren", "Refresh")) { Task { await model.load() } }
                    }.padding(RVSpacing.m)
                }
                .overlay(alignment: .topLeading) {
                    if let text = model.staleText {
                        Label(text, systemImage: "wifi.exclamationmark").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                            // Rechts liegen die runden Kartenknöpfe.
                            .padding(RVSpacing.m).padding(.trailing, RVSpacing.xxxl * 2).allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 240)
                // Die Bedienfläche liegt weich über der Karte statt hart darunter.
                ScrollView {
                    VStack(spacing: RVSpacing.m) {
                        SOSButton(safety: safety.safety) {
                            Task { await ride.begin(mode: .alert) }
                            showSOS = true
                        }.padding(.horizontal, RVSpacing.l)
                        setupRow
                        RideStartButtons().padding(.horizontal, RVSpacing.l)
                        if ride.rideActive && !ride.status.isEmpty {
                            Text(ride.status).font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                        }
                        sharingRow
                        links
                    }.padding(.vertical, RVSpacing.l)
                }
                .frame(maxHeight: 380)
                .background(AppColor.background)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l * 1.5, style: .continuous))
                // Schatten an einer einfachen Fläche statt am ganzen Inhalt: Über der bewegten Karte müsste iOS ihn sonst je Bild neu berechnen.
                .background(RoundedRectangle(cornerRadius: RVRadius.l * 1.5, style: .continuous).fill(AppColor.background)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: -4))
                .padding(.top, -RVSpacing.xl)
            }
            .background(AppColor.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showSOS) { SafetyView() }
            .navigationDestination(isPresented: $showSetup) { SafetySetupView(vm: safety) }
        }
        .onAppear { share.restore(); model.locate(); openRequested(); Task { await safety.refresh() } }
        .onChange(of: sosRequest) { _ in openRequested() }
        // Nur solange die Karte selbst zu sehen ist, nicht unter Tankstellen, Clubs oder den Einstellungen; beim Zurückkommen sofort neu.
        .task(id: isActive && mapVisible) {
            guard isActive && mapVisible else { return }
            var opened = true
            while !Task.isCancelled {
                // Während einer Fahrt läuft die App im Hintergrund weiter; die Karte sieht dann niemand.
                if UIApplication.shared.applicationState != .background {
                    await model.load()
                    // Nur solange SOS noch nicht bereit ist: beim Öffnen des Tabs, danach nur bei offener Kontaktanfrage
                    // (die andere Person nimmt auf ihrem Handy an).
                    if !SOSButton.ready(safety.safety) && (opened || !safety.safety.featureRows("contacts").isEmpty) { try? await safety.refreshNow() }
                    opened = false
                }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    private func openRequested() {
        guard sosRequest != handledRequest else { return }
        handledRequest = sosRequest
        showSOS = true
    }

    private var setupRow: some View {
        RVGroup {
            Button { showSetup = true } label: {
                RVListRow(icon: "checkmark.shield", title: featureText("SOS einrichten", "Set up SOS"),
                          subtitle: SOSButton.ready(safety.safety) ? featureText("Eingerichtet – Kontakte, Sturzerkennung, Sturztest", "Set up – contacts, fall detection, fall test")
                                                                  : featureText("Noch nicht fertig", "Not finished yet"),
                          tint: SOSButton.ready(safety.safety) ? AppColor.success : AppColor.warning)
            }.buttonStyle(.plain)
        }
    }

    private var sharingRow: some View {
        RVGroup {
            NavigationLink { LiveShareSettingsView() } label: {
                RVListRow(icon: share.enabled ? "location.circle.fill" : "location.slash", title: featureText("Standort beim Fahren", "Location while riding"),
                          subtitle: sharingText, tint: share.enabled ? AppColor.success : AppColor.textSecondary)
            }.buttonStyle(.plain)
        }
    }

    private var sharingText: String {
        guard share.enabled else {
            return share.positionStopPending
                ? featureText("Aus – der Server bestätigt es noch", "Off – waiting for the server to confirm")
                : featureText("Aus – niemand sieht dich", "Off – nobody sees you")
        }
        let names = [share.friends ? featureText("Freunde", "Friends") : nil, share.club ? "Clubs" : nil, share.everyone ? featureText("Alle", "Everyone") : nil]
            .compactMap { $0 }.joined(separator: ", ")
        if share.needsAlways { return featureText("„Standort: Immer“ fehlt", "“Location: Always” missing") }
        if share.insideZone { return featureText("In deiner Zone – nichts wird gesendet", "Inside your zone – nothing is sent") }
        return (share.sending ? featureText("Gerade sichtbar für ", "Visible now to ") : featureText("Bereit für ", "Ready for ")) + names
    }

    private var links: some View {
        RVGroup {
            row("person.3", "Clubs", featureText("Chat, Ausfahrten, Mitglieder", "Chat, rides, members")) { ClubsView() }
            RVDivider()
            row("person.2", featureText("Freunde", "Friends"), featureText("Anfragen und einmalig teilen", "Requests and one-off sharing")) { FriendsMapView() }
            RVDivider()
            row("arrow.triangle.turn.up.right.diamond", "Navi", featureText("Ziel wählen, Landstraße meiden", "Pick a destination, avoid main roads")) { NaviView() }
            RVDivider()
            row("fuelpump", featureText("Tanken & Laden", "Fuel & charging"), featureText("Tankstellen und Ladesäulen", "Fuel stations and chargers")) { FuelStationsView() }
            RVDivider()
            row("chart.xyaxis.line", featureText("Meine Fahrten", "My rides"), featureText("Strecke, Route, Tempo", "Distance, route, speed")) { RideLogView() }
        }
    }

    private func row<Destination: View>(_ icon: String, _ title: String, _ subtitle: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: { RVListRow(icon: icon, title: title, subtitle: subtitle) }.buttonStyle(.plain)
    }
}
