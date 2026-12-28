import SwiftUI
import MapKit

/// „Meine Fahrten“: Strecke, Dauer, Durchschnitts- und Höchstgeschwindigkeit der letzten Fahrten. Daten bleiben auf dem Gerät.
/// Gleiche Inhalte wie Android `RideLogScreen`.
struct RideLogView: View {
    @State private var rides: [RideRecord] = []
    @State private var progress = RideProgress()
    @State private var loaded = false
    @State private var confirmClear = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !rides.isEmpty {
                    RVSectionHeader(title: featureText("Übersicht", "Overview"))
                    RideLogOverview(rides: rides, progress: progress)
                }
                RVSectionHeader(title: featureText("Geschwindigkeit", "Speed"))
                SpeedometerView()
                if !rides.isEmpty { list } else if loaded { empty }
            }
            .padding(.bottom, RVSpacing.xl)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Meine Fahrten", "My rides"))
        .navigationBarTitleDisplayMode(.inline)
        // Bei jedem Anzeigen neu lesen: Inzwischen kann eine Fahrt dazugekommen sein.
        .onAppear { reload() }
        .confirmationDialog(featureText("Alle Fahrten löschen?", "Delete all rides?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(featureText("Alle löschen", "Delete all"), role: .destructive) { RideLog.clear(); reload() }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Auch Rekorde, Abzeichen und deine Wochenserie werden gelöscht. Das lässt sich nicht rückgängig machen.", "Records, badges and your weekly streak are deleted too. This cannot be undone."))
        }
    }

    private func reload() {
        rides = RideLog.load()
        progress = RideProgressStore.current()
        loaded = true
    }

    @ViewBuilder private var list: some View {
        ForEach(RideLogMath.months(rides)) { month in RideLogMonthSection(month: month) }
        Button(featureText("Alle löschen", "Delete all")) { confirmClear = true }
            .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
    }

    private var empty: some View {
        VStack(spacing: RVSpacing.m) {
            RVIconTile(icon: "road.lanes", tint: AppColor.accent, size: 52)
            Text(featureText("Noch keine Fahrt aufgezeichnet", "No ride recorded yet")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Starte eine Fahrt unter „Fahrt & Sturzerkennung“. Strecke und Geschwindigkeit werden nur auf deinem Gerät gespeichert.", "Start a ride under “Ride & fall detection”. Distance and speed are stored on your device only."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(RVSpacing.xl)
    }
}

struct RideDetailView: View {
    let ride: RideRecord
    /// Nur gültige Punkte: Eine beschädigte Koordinate darf die Karte nicht stören.
    private var route: [CLLocationCoordinate2D] {
        ride.route.filter { $0.count == 2 }.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }.filter { CLLocationCoordinate2DIsValid($0) }
    }
    private var csv: String {
        "start,duration_seconds,distance_meters,average_kmh,max_kmh\n\(ISO8601DateFormatter().string(from:ride.startedAt)),\(ride.durationSeconds),\(ride.distanceMeters),\(ride.averageSpeedMps*3.6),\(ride.maxSpeedMps*3.6)"
    }
    var body: some View {
        List {
            if route.count > 1 {
                RVMapView(route: route)
                    .frame(height: 240).listRowInsets(EdgeInsets())
            }
            LabeledContent(featureText("Start", "Start"),value:ride.startedAt.formatted(date:.abbreviated,time:.shortened))
            LabeledContent(featureText("Ende", "End"),value:ride.startedAt.addingTimeInterval(RideLogMath.clean(ride.durationSeconds)).formatted(date:.abbreviated,time:.shortened))
            LabeledContent(featureText("Dauer", "Duration"),value:RideLogFormat.duration(ride.durationSeconds))
            LabeledContent(featureText("Strecke", "Distance"),value:RideLogFormat.km(ride.distanceMeters, digits: 2) + " km")
            LabeledContent(featureText("Durchschnitt", "Average"),value:RideLogFormat.kmh(ride.averageSpeedMps, digits: 1))
            LabeledContent(featureText("Höchstgeschwindigkeit", "Top speed"),value:RideLogFormat.kmh(ride.maxSpeedMps, digits: 1))
            Text(route.count > 1 ? featureText("Strecke und Zusammenfassung bleiben auf deinem Gerät.", "Route and summary stay on your device.") : featureText("Die Zusammenfassung bleibt auf deinem Gerät. Eine genaue Route wurde nicht gespeichert.", "This summary stays on your device. No detailed route was recorded.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            NavigationLink { RideShareCardView(ride: ride) } label: { Label(featureText("Als Karte teilen", "Share as a card"),systemImage:"photo") }
            ShareLink(item:csv) { Label(featureText("Fahrt als CSV teilen", "Share ride as CSV"),systemImage:"square.and.arrow.up") }
        }.navigationTitle(featureText("Fahrtdetails", "Ride details"))
    }
}
