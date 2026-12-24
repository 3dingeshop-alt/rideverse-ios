import WidgetKit
import SwiftUI
import CoreLocation

/// Günstigste offene Tankstellen (Super E5) in der Nähe. Der Standort geht grob gerundet an den RideVerse-Server.
struct FuelPriceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RideVerseFuelWidget", provider: FuelPriceProvider()) { entry in
            FuelPriceWidgetView(entry: entry)
        }
        .configurationDisplayName("Spritpreise")
        .description("Die günstigsten Tankstellen (Super E5) in deiner Nähe.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FuelPrice: Decodable, Identifiable {
    let name: String
    let place: String
    let price: Double
    let distanceKm: Double
    let latitude: Double
    let longitude: Double
    var id: String { "\(latitude),\(longitude)" }
    var mapsURL: URL { URL(string: "rideverse://maps?lat=\(latitude)&lon=\(longitude)") ?? URL(string: "rideverse://fuel")! }
}

struct FuelPriceEntry: TimelineEntry {
    let date: Date
    var stations: [FuelPrice] = []
    var message: String?
}

private struct FuelPriceReply: Decodable { let stations: [FuelPrice] }

/// Ein einzelner Standort für das Widget.
@MainActor private final class WidgetLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    func fetch() async -> CLLocation? {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        guard manager.isAuthorizedForWidgetUpdates else { return nil }
        if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 30 * 60 { return last }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
            Task { try? await Task.sleep(nanoseconds: 10_000_000_000); self.finish(nil) }
        }
    }

    private func finish(_ value: CLLocation?) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: value)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let value = locations.last
        Task { @MainActor in self.finish(value) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}

struct FuelPriceProvider: TimelineProvider {
    private static let endpoint = URL(string: "https://europe-west3-scootverse-d7c90.cloudfunctions.net/fuelWidget")!
    private static let sample = FuelPriceEntry(date: Date(), stations: [
        FuelPrice(name: "Tankstelle", place: "In der Nähe", price: 1.679, distanceKm: 1.2, latitude: 51, longitude: 10),
        FuelPrice(name: "Tankstelle", place: "In der Nähe", price: 1.699, distanceKm: 2.4, latitude: 51, longitude: 10.1),
    ])

    func placeholder(in context: Context) -> FuelPriceEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (FuelPriceEntry) -> Void) {
        if context.isPreview { completion(Self.sample) } else { Task { completion(await load()) } }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelPriceEntry>) -> Void) {
        Task {
            let entry = await load()
            // iOS entscheidet selbst, wann wirklich neu geladen wird.
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(entry.message == nil ? 45 * 60 : 15 * 60))))
        }
    }

    private func load() async -> FuelPriceEntry {
        guard let here = await WidgetLocation().fetch() else {
            return FuelPriceEntry(date: Date(), message: "Standort in RideVerse erlauben.")
        }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let round2 = { (value: Double) in (value * 100).rounded() / 100 }
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "latitude": round2(here.coordinate.latitude), "longitude": round2(here.coordinate.longitude), "type": "e5",
        ])
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONDecoder().decode(FuelPriceReply.self, from: data) else {
            return FuelPriceEntry(date: Date(), message: "Preise gerade nicht erreichbar.")
        }
        return FuelPriceEntry(date: Date(), stations: reply.stations, message: reply.stations.isEmpty ? "Keine offene Tankstelle in der Nähe." : nil)
    }
}

private struct FuelPriceWidgetView: View {
    let entry: FuelPriceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(title: "Super E5", tint: WP.lime)
            if let message = entry.message {
                Spacer(minLength: 0)
                Text(message).font(.system(size: 12)).foregroundColor(WP.mute)
                Spacer(minLength: 0)
            } else if family == .systemSmall, let first = entry.stations.first {
                Spacer(minLength: 0)
                Text(price(first.price)).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundColor(.white)
                Text(first.name).font(.system(size: 13, weight: .bold)).foregroundColor(WP.lime).lineLimit(1)
                Text(String(format: "%.1f km · %@", first.distanceKm, first.place)).font(.system(size: 10)).foregroundColor(WP.mute).lineLimit(1)
                Spacer(minLength: 0)
            } else {
                ForEach(entry.stations.prefix(3)) { station in
                    Link(destination: station.mapsURL) {
                        HStack(spacing: 8) {
                            Text(price(station.price)).font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundColor(.white)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(station.name).font(.system(size: 12, weight: .bold)).foregroundColor(WP.lime).lineLimit(1)
                                Text(String(format: "%.1f km · %@", station.distanceKm, station.place)).font(.system(size: 9)).foregroundColor(WP.mute).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            Text("Tankerkönig / MTS-K · \(entry.date.formatted(date: .omitted, time: .shortened))").font(.system(size: 8)).foregroundColor(WP.mute)
        }
        .widgetURL(family == .systemSmall ? entry.stations.first?.mapsURL ?? URL(string: "rideverse://fuel") : URL(string: "rideverse://fuel"))
        .widgetBackground()
    }

    private func price(_ value: Double) -> String { String(format: "%.2f €", locale: Locale(identifier: "de_DE"), value) }
}
