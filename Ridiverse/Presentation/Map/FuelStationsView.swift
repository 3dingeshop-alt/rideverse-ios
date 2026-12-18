import SwiftUI
import CoreLocation
import MapKit

struct FuelStation: Identifiable {
    let id: String
    let name: String
    let address: String
    let coordinate: CLLocationCoordinate2D
    /// Meter Luftlinie.
    let distance: Double
    var prices: [String: Double] = [:]
    var isOpen: Bool?
}

/// Empfehlung = Preis plus Umweg: Jeder Kilometer Luftlinie zählt wie ein Aufpreis je Liter. Geschlossene zuletzt.
enum FuelRanking {
    /// Aufpreis in Euro je Liter und Kilometer Entfernung.
    static let perKilometer = 0.012
    static func sorted(_ stations: [FuelStation], fuel: String) -> [FuelStation] {
        stations.sorted { a, b in key(a, fuel) < key(b, fuel) }
    }
    private static func key(_ station: FuelStation, _ fuel: String) -> (Int, Double) {
        let closed = station.isOpen == false ? 1 : 0
        guard let price = station.prices[fuel] else { return (closed + 2, station.distance) }
        return (closed, price + station.distance / 1000 * perKilometer)
    }
}

@MainActor final class FuelStationsModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var stations: [FuelStation] = []
    @Published var message: String?
    @Published var busy = false
    @Published var searched = false
    @Published var attribution = ""
    @Published var fuel = UserDefaults.standard.string(forKey: "rideverse.fuel") ?? "e5" {
        didSet { UserDefaults.standard.set(fuel, forKey: "rideverse.fuel") }
    }
    private let location = CLLocationManager()
    private let api = SafetyViewModel()

    override init() { super.init(); location.delegate = self; location.desiredAccuracy = kCLLocationAccuracyHundredMeters }

    var sorted: [FuelStation] { FuelRanking.sorted(stations, fuel: fuel) }

    func load() {
        guard !busy else { return }
        busy = true; message = nil
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: location.requestLocation()
        default:
            busy = false
            message = featureText("Bitte erlaube den Standort in den iPhone-Einstellungen, um deine Umgebung zu suchen.", "Allow location in iPhone settings to search nearby.")
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.busy else { return }
            if [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) { manager.requestLocation() }
            else if [.denied, .restricted].contains(manager.authorizationStatus) { self.busy = false }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.busy = false
            self.message = featureText("Dein Standort ist gerade nicht verfügbar. Bitte erneut versuchen.", "Your location is unavailable. Please try again.")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations values: [CLLocation]) {
        guard let value = values.last else { return }
        Task { @MainActor in await self.search(around: value) }
    }

    private func search(around here: CLLocation) async {
        defer { busy = false; searched = true }
        func distance(_ coordinate: CLLocationCoordinate2D) -> Double {
            CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: here)
        }
        let response = try? await api.call("getMobilityStations", ["latitude": here.coordinate.latitude, "longitude": here.coordinate.longitude, "kind": "fuel"])
        let priced: [FuelStation] = (response?.featureRows("stations") ?? []).compactMap { row in
            guard let lat = (row["latitude"] as? NSNumber)?.doubleValue, let lon = (row["longitude"] as? NSNumber)?.doubleValue else { return nil }
            let values = row.featureRecord("prices")
            let prices = Dictionary(uniqueKeysWithValues: ["e5", "e10", "diesel"].compactMap { key -> (String, Double)? in
                (values[key] as? NSNumber).map { (key, $0.doubleValue) }
            })
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return FuelStation(id: row.featureString("id"), name: row.featureString("name"), address: row.featureString("address"),
                               coordinate: point, distance: distance(point), prices: prices, isOpen: row["isOpen"] as? Bool)
        }
        if !priced.isEmpty {
            stations = priced
            attribution = response?.featureString("attribution") ?? ""
            return
        }
        // Ohne Preisdienst bleibt die Suche über Apple Karten.
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = featureText("Tankstelle", "petrol station")
        request.region = MKCoordinateRegion(center: here.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15))
        request.resultTypes = .pointOfInterest
        do {
            let result = try await MKLocalSearch(request: request).start()
            stations = result.mapItems.prefix(30).enumerated().map { index, item in
                let mark = item.placemark
                return FuelStation(id: "apple-\(index)", name: item.name ?? "Station",
                                   address: [mark.thoroughfare, mark.subThoroughfare, mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " "),
                                   coordinate: mark.coordinate, distance: distance(mark.coordinate))
            }
            attribution = featureText("Orte: Apple Karten · derzeit ohne Preise", "Places: Apple Maps · no prices right now")
        } catch {
            message = featureText("Die Suche konnte nicht geladen werden. Bitte erneut versuchen.", "Search could not load. Please try again.")
        }
    }
}

/// Tankstellen in der Nähe: Sorte wählen, Empfehlung oben, Preis groß daneben.
struct FuelStationsView: View {
    @StateObject private var vm = FuelStationsModel()

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.m) {
                Picker(featureText("Kraftstoff", "Fuel type"), selection: $vm.fuel) {
                    Text("Super E5").tag("e5"); Text("E10").tag("e10"); Text("Diesel").tag("diesel")
                }.pickerStyle(.segmented).padding(.horizontal, RVSpacing.l)
                if vm.busy { ProgressView().tint(AppColor.accent).padding(RVSpacing.xxxl) }
                if vm.searched && vm.stations.isEmpty && !vm.busy {
                    Text(featureText("Keine Stationen in deiner Nähe gefunden.", "No nearby stations found."))
                        .foregroundColor(AppColor.textSecondary).padding(RVSpacing.xl)
                }
                if !vm.stations.isEmpty {
                    RVGroup {
                        ForEach(Array(vm.sorted.enumerated()), id: \.element.id) { index, station in
                            if index > 0 { RVDivider(inset: RVSpacing.l) }
                            Button { open(station) } label: { row(station, recommended: index == 0 && station.prices[vm.fuel] != nil) }.buttonStyle(.plain)
                        }
                    }
                    Text(vm.attribution).font(.caption).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                    Text(featureText("Empfehlung = Preis und Entfernung zusammen. Antippen startet die Route in Apple Karten.", "Recommendation combines price and distance. Tap to get directions in Apple Maps."))
                        .font(.caption).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
                }
            }.padding(.vertical, RVSpacing.m)
        }
        .background(AppColor.background.ignoresSafeArea()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Tankstellen", "Fuel stations")).navigationBarTitleDisplayMode(.inline)
        .refreshable { vm.load() }
        .task { if !vm.searched { vm.load() } }
        .toast($vm.message)
    }

    private func row(_ station: FuelStation, recommended: Bool) -> some View {
        HStack(spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                if recommended { RVBadge(text: featureText("Empfehlung", "Recommended")) }
                Text(station.name).font(.body.weight(.semibold)).lineLimit(1)
                Text(station.address).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                HStack(spacing: RVSpacing.s) {
                    Text(String(format: "%.1f km", station.distance / 1000))
                    if let open = station.isOpen {
                        Text(open ? featureText("geöffnet", "open") : featureText("geschlossen", "closed"))
                            .foregroundColor(open ? AppColor.success : AppColor.error)
                    }
                }.font(.caption)
            }
            Spacer(minLength: RVSpacing.s)
            if let price = station.prices[vm.fuel] {
                Text(priceText(price)).font(.title2.weight(.bold).monospacedDigit()).foregroundColor(recommended ? AppColor.accent : AppColor.textPrimary)
            } else {
                Text("–").font(.title2).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m).contentShape(Rectangle())
    }

    private func priceText(_ price: Double) -> String {
        let text = String(format: "%.3f €", price)
        return Locale.current.decimalSeparator == "," ? text.replacingOccurrences(of: ".", with: ",") : text
    }

    private func open(_ station: FuelStation) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: station.coordinate))
        item.name = station.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
