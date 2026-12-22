import SwiftUI

/// V15: Fahrtenübersicht in der Garage – Kilometer der letzten 7 Tage, der gespeicherten Fahrten und Höchstgeschwindigkeit.
/// Liest nur das Fahrtenbuch auf dem Gerät (`RideLog`), nichts wird übertragen. Die Fahrten sind keinem Fahrzeug zugeordnet.
struct GarageRideStrip: View {
    @State private var rides: [RideRecord] = []

    private var weekMeters: Double {
        let start = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        return rides.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.distanceMeters }
    }
    private var totalMeters: Double { rides.reduce(0) { $0 + $1.distanceMeters } }
    private var topSpeedMps: Double { rides.map(\.maxSpeedMps).max() ?? 0 }

    private func km(_ meters: Double) -> String {
        let value = meters / 1000
        return String(format: value < 100 ? "%.1f" : "%.0f", locale: Locale.current, value)
    }

    var body: some View {
        Group {
            if rides.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(featureText("Noch keine Fahrten", "No rides yet")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    Text(featureText("Aufgezeichnete Fahrten erscheinen hier mit Kilometern und Tempo.", "Recorded rides show up here with distance and speed."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    RVStat(value: km(weekMeters), label: featureText("km in 7 Tagen", "km in 7 days")).frame(maxWidth: .infinity)
                    RVStat(value: km(totalMeters), label: rides.count == 1 ? featureText("km, 1 Fahrt", "km, 1 ride") : featureText("km, \(rides.count) Fahrten", "km, \(rides.count) rides")).frame(maxWidth: .infinity)
                    RVStat(value: String(format: "%.0f", topSpeedMps * 3.6), label: featureText("km/h Spitze", "km/h top")).frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear { rides = RideLog.load() }
    }
}
