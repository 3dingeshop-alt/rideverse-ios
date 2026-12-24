import SwiftUI
import MapKit

/// „Meine Fahrten“: Strecke, Dauer, Durchschnitts- und Höchstgeschwindigkeit der letzten Fahrten. Daten bleiben auf dem Gerät.
/// Gleiche Inhalte wie Android `RideLogScreen`.
struct RideLogView: View {
    @State private var rides = RideLog.load()
    @State private var confirmClear = false

    private func kmh(_ mps: Double) -> String { String(format: "%.0f km/h", mps * 3.6) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                RVSectionHeader(title: featureText("Geschwindigkeit", "Speed"))
                SpeedometerView()
                Spacer().frame(height: RVSpacing.m)
                if rides.isEmpty {
                    Text(featureText("Noch keine Fahrt aufgezeichnet. Starte eine Fahrt unter „Fahrt & Sturzerkennung“. Strecke und Geschwindigkeit werden nur auf deinem Gerät gespeichert.", "No ride recorded yet. Start a ride under “Ride & fall detection”. Distance and speed are stored on your device only."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
                } else {
                    RVSectionHeader(title: featureText("Letzte Fahrten", "Recent rides"))
                    RVGroup {
                        ForEach(Array(rides.enumerated()), id: \.offset) { index, ride in
                            if index > 0 { RVDivider() }
                            NavigationLink { RideDetailView(ride:ride) } label: { VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: "%.1f km · %d min", ride.distanceMeters / 1000, max(1, Int(ride.durationSeconds / 60)))).font(.headline).foregroundColor(AppColor.textPrimary)
                                Text("\(featureText("Ø ", "Avg ")) \(kmh(ride.averageSpeedMps)) · \(featureText("Höchstens ", "Max ")) \(kmh(ride.maxSpeedMps))").font(.footnote).foregroundColor(AppColor.textSecondary)
                                Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundColor(AppColor.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                            }.buttonStyle(.plain)
                        }
                    }
                    Button(featureText("Alle löschen", "Delete all")) { confirmClear = true }
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
                }
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Meine Fahrten", "My rides"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(featureText("Alle Fahrten löschen?", "Delete all rides?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(featureText("Alle löschen", "Delete all"), role: .destructive) { RideLog.clear(); rides = [] }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Auch Rekorde, Abzeichen und deine Wochenserie werden gelöscht. Das lässt sich nicht rückgängig machen.", "Records, badges and your weekly streak are deleted too. This cannot be undone."))
        }
    }
}

private struct RideDetailView: View {
    let ride: RideRecord
    @EnvironmentObject var auth: AuthViewModel
    private var csv: String {
        "start,duration_seconds,distance_meters,average_kmh,max_kmh\n\(ISO8601DateFormatter().string(from:ride.startedAt)),\(ride.durationSeconds),\(ride.distanceMeters),\(ride.averageSpeedMps*3.6),\(ride.maxSpeedMps*3.6)"
    }
    var body: some View {
        List {
            if ride.route.count > 1 {
                RVMapView(route: ride.route.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) })
                    .frame(height: 240).listRowInsets(EdgeInsets())
            }
            LabeledContent(featureText("Start", "Start"),value:ride.startedAt.formatted(date:.abbreviated,time:.shortened))
            LabeledContent(featureText("Ende", "End"),value:ride.startedAt.addingTimeInterval(ride.durationSeconds).formatted(date:.abbreviated,time:.shortened))
            LabeledContent(featureText("Dauer", "Duration"),value:String(format:"%.1f min",ride.durationSeconds/60))
            LabeledContent(featureText("Strecke", "Distance"),value:String(format:"%.2f km",ride.distanceMeters/1000))
            LabeledContent(featureText("Durchschnitt", "Average"),value:String(format:"%.1f km/h",ride.averageSpeedMps*3.6))
            LabeledContent(featureText("Höchstgeschwindigkeit", "Top speed"),value:String(format:"%.1f km/h",ride.maxSpeedMps*3.6))
            Text(ride.route.count > 1 ? featureText("Strecke und Zusammenfassung bleiben auf deinem Gerät.", "Route and summary stay on your device.") : featureText("Die Zusammenfassung bleibt auf deinem Gerät. Eine genaue Route wurde nicht gespeichert.", "This summary stays on your device. No detailed route was recorded.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            NavigationLink { RideShareCardView(ride: ride) } label: { Label(featureText("Als Karte teilen", "Share as a card"),systemImage:"photo") }
            ShareLink(item:csv) { Label(featureText("Fahrt als CSV teilen", "Share ride as CSV"),systemImage:"square.and.arrow.up") }
        }.navigationTitle(featureText("Fahrtdetails", "Ride details"))
    }
}
