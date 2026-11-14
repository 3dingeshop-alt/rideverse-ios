import SwiftUI

/// „Meine Fahrten“: Strecke, Dauer, Durchschnitts- und Höchstgeschwindigkeit der letzten Fahrten. Daten bleiben auf dem Gerät.
/// Gleiche Inhalte wie Android `RideLogScreen`.
struct RideLogView: View {
    @State private var rides = RideLog.load()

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
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(format: "%.1f km · %d min", ride.distanceMeters / 1000, max(1, Int(ride.durationSeconds / 60)))).font(.headline).foregroundColor(AppColor.textPrimary)
                                Text("\(featureText("Ø ", "Avg ")) \(kmh(ride.averageSpeedMps)) · \(featureText("Höchstens ", "Max ")) \(kmh(ride.maxSpeedMps))").font(.footnote).foregroundColor(AppColor.textSecondary)
                                Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundColor(AppColor.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                        }
                    }
                    Button(featureText("Alle löschen", "Delete all")) { RideLog.clear(); rides = [] }
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
                }
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Meine Fahrten", "My rides"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
