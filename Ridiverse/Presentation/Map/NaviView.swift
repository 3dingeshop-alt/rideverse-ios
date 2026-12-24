import SwiftUI
import MapKit

/// Navi: Ziel suchen oder die Karte unter das Fadenkreuz schieben, auf Wunsch die Landstraße meiden.
struct NaviView: View {
    @StateObject private var location = CurrentLocationOnce()
    @AppStorage("rideverse.navi.avoidMainRoads") private var avoidMainRoads = true
    @State private var query = ""
    @State private var mapCenter: CLLocationCoordinate2D?
    @State private var target: CLLocationCoordinate2D?
    @State private var recenterToken = 0
    @State private var destination: CLLocationCoordinate2D?
    @State private var route: NaviRoute?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            searchField
            ZStack {
                RVMapView(pins: pins, route: route?.points ?? [], showsUser: true, recenterToken: recenterToken, center: target,
                          onCenterChange: { mapCenter = $0 })
                if route == nil {
                    Image(systemName: "plus.viewfinder").font(.largeTitle.weight(.semibold)).foregroundColor(AppColor.accent)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            panel
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle("Navi")
        .navigationBarTitleDisplayMode(.inline)
        .task { await jumpToMe() }
        .onChange(of: avoidMainRoads) { _ in if destination != nil { Task { await plan() } } }
    }

    private var searchField: some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: "magnifyingglass").foregroundColor(AppColor.textSecondary)
            TextField(featureText("Wohin möchtest du?", "Where to?"), text: $query)
                .submitLabel(.search)
                .onSubmit { Task { await search() } }
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.s)
    }

    private var pins: [RVMapPin] {
        destination.map { [RVMapPin(id: "destination", coordinate: $0, title: featureText("Ziel", "Destination"), symbol: "flag.checkered")] } ?? []
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Toggle(featureText("Landstraße meiden, Feldwege bevorzugen", "Avoid main roads, prefer tracks"), isOn: $avoidMainRoads)
                .font(.subheadline.weight(.semibold)).tint(AppColor.accent)
            if let message { Text(message).font(.footnote).foregroundColor(AppColor.warning) }
            if let route {
                Text(summary(route)).font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                Text(featureText("Achte auf die Schilder: Viele Feldwege sind für Kraftfahrzeuge gesperrt.", "Watch the signs: many tracks are closed to motor vehicles."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                HStack(spacing: RVSpacing.s) {
                    Button(featureText("Neues Ziel", "New destination")) { reset() }.buttonStyle(.bordered)
                    Button(featureText("In Apple Karten", "Open in Apple Maps")) { openAppleMaps() }.buttonStyle(.bordered)
                }
                .tint(AppColor.accent)
                Text(route.attribution).font(.caption2).foregroundColor(AppColor.textSecondary)
            } else {
                Button {
                    destination = mapCenter
                    Task { await plan() }
                } label: {
                    if busy { ProgressView().tint(AppColor.onBrand) } else { Text(featureText("Hierhin fahren", "Ride here")) }
                }
                .buttonStyle(SafetyPrimaryStyle())
                .disabled(busy || mapCenter == nil)
            }
        }
        .padding(RVSpacing.l)
    }

    private func summary(_ route: NaviRoute) -> String {
        let km = String(format: "%.1f", locale: Locale.current, route.distanceMeters / 1000)
        let minutes = max(1, Int((route.seconds / 60).rounded()))
        return featureText("\(km) km · etwa \(minutes) Min.", "\(km) km · about \(minutes) min")
    }

    private func jumpToMe() async {
        guard let here = await location.fetch() else { return }
        target = here.coordinate
        recenterToken += 1
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        message = nil
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let mapCenter { request.region = MKCoordinateRegion(center: mapCenter, latitudinalMeters: 50_000, longitudinalMeters: 50_000) }
        guard let found = try? await MKLocalSearch(request: request).start(), let first = found.mapItems.first else {
            message = featureText("Ort nicht gefunden.", "Place not found.")
            return
        }
        reset()
        target = first.placemark.coordinate
        recenterToken += 1
    }

    private func plan() async {
        guard let destination, !busy else { return }
        busy = true
        message = nil
        route = nil
        defer { busy = false }
        guard let here = await location.fetch() else {
            self.destination = nil
            message = featureText("Dein Standort ist nicht verfügbar. Bitte erlaube ihn in den Einstellungen.", "Your location is unavailable. Please allow it in Settings.")
            return
        }
        do {
            route = try await NaviRepository().route(from: here.coordinate, to: destination, avoidMainRoads: avoidMainRoads)
        } catch {
            self.destination = nil
            message = error.localizedDescription
        }
    }

    private func reset() {
        route = nil
        destination = nil
        message = nil
    }

    private func openAppleMaps() {
        guard let destination else { return }
        MKMapItem(placemark: MKPlacemark(coordinate: destination))
            .openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
