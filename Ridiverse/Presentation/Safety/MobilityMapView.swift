import SwiftUI
import CoreLocation
import MapKit

struct MobilityStation: Identifiable {
    let id: String
    let name: String
    let address: String
    let coordinate: CLLocationCoordinate2D
    let detail: String
}
@MainActor final class MobilityViewModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var stations: [MobilityStation] = []
    @Published var message: String?
    @Published var busy = false
    @Published var attribution = ""
    @Published var vehicle = ""
    @Published var connector = "socket"
    @Published var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.1657, longitude: 10.4515), span: MKCoordinateSpan(latitudeDelta: 5, longitudeDelta: 5))
    private let location = CLLocationManager()
    private let api = SafetyViewModel()
    override init() { super.init(); location.delegate = self; location.desiredAccuracy = kCLLocationAccuracyHundredMeters }
    func load() {
        guard !busy else { return }; busy = true
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        else if location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse { location.requestLocation() }
        else { busy = false; message = featureText("Bitte Standort für die Umgebungssuche erlauben.", "Please allow location for nearby search.") }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if busy && (manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways) { manager.requestLocation() }
        else if manager.authorizationStatus == .denied { busy = false }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { busy = false; message = error.localizedDescription }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let value = locations.last, abs(value.timestamp.timeIntervalSinceNow) < 120, value.horizontalAccuracy >= 0 else { busy = false; return }
        manager.stopUpdatingLocation()
        Task {
            defer { busy = false }
            do {
                let result = try await api.call("getMobilityStations", ["latitude":value.coordinate.latitude,"longitude":value.coordinate.longitude,"connector":connector])
                stations = result.featureRows("stations").compactMap { data in
                    guard let lat = data["latitude"] as? Double, let lon = data["longitude"] as? Double else { return nil }
                    let prices = data.featureRecord("prices")
                    let detail = prices.isEmpty ? (data["connections"] as? [String] ?? []).joined(separator: ", ") : ["e5","e10","diesel"].map { "\($0.uppercased()): \(prices[$0] as? NSNumber ?? 0)" }.joined(separator: " · ")
                    return MobilityStation(id:data.featureString("id"),name:data.featureString("name"),address:data.featureString("address"),coordinate:CLLocationCoordinate2D(latitude:lat,longitude:lon),detail:detail)
                }
                attribution = result.featureString("attribution")
                let selected = result.featureRecord("vehicle"); vehicle = selected.featureString("brand") + " " + selected.featureString("model")
                region = MKCoordinateRegion(center:value.coordinate,span:MKCoordinateSpan(latitudeDelta:0.15,longitudeDelta:0.15))
            } catch { message = featureText(error.localizedDescription,"Map data could not be loaded. Check permissions and provider setup.") }
        }
    }
}
struct MobilityMapView: View {
    @StateObject private var vm = MobilityViewModel()
    @State private var consent = false
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text(featureText("Die Suche nutzt dein ausgewähltes Garagenfahrzeug. Kraftstoff und Anschluss müssen für dein Modell freigegeben sein. Eine freie Ladesäule wird nicht garantiert.", "Search uses your selected garage vehicle. Fuel and connector must be approved for your model. Charger availability is not guaranteed.")).font(.footnote)
            Toggle(featureText("Standort für diese Suche und die Karte verwenden", "Use location for this search and map"), isOn: $consent)
            Picker(featureText("Ladeanschluss", "Charging connector"), selection: $vm.connector) { Text("Schuko").tag("socket"); Text("Type 2").tag("type2"); Text("CCS").tag("ccs") }.pickerStyle(.segmented)
            Button(featureText("Umgebung auf Karte anzeigen", "Show nearby stations")) { vm.load() }.disabled(!consent || vm.busy)
            if vm.busy { ProgressView().tint(AppColor.volt) }
            if consent && !vm.attribution.isEmpty {
                Text(vm.vehicle).font(.headline).foregroundColor(AppColor.volt)
                Map(coordinateRegion:$vm.region,annotationItems:vm.stations) { station in MapAnnotation(coordinate:station.coordinate) {
                    VStack(spacing:2) { Image(systemName:"mappin.circle.fill").font(.title).foregroundColor(AppColor.volt); Text(station.name).font(.caption2).padding(4).background(AppColor.surfaceDark).clipShape(RoundedRectangle(cornerRadius:5)) }
                } }.frame(height:380).clipShape(RoundedRectangle(cornerRadius:16))
                Text(vm.attribution).font(.caption).foregroundColor(AppColor.onDarkMuted)
                if vm.stations.isEmpty { Text(featureText("Keine passenden Stationen in den gelieferten Daten gefunden.", "No matching stations found in the supplied data.")) }
                ForEach(vm.stations) { station in FeatureCard(title:station.name) { Text(station.address); Text(station.detail).font(.caption) } }
            }
        }.padding(20) }.background(AppColor.backgroundDark).foregroundColor(AppColor.onDark).navigationTitle(featureText("Tankstellen & Ladepunkte", "Fuel & charging map")).toast($vm.message,isError:true)
    }
}
