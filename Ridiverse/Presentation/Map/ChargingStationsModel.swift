import SwiftUI
import CoreLocation
import MapKit
import FirebaseAuth
import FirebaseFunctions

/// Umschalter „Tanken / Laden“.
enum NearbyMode: Hashable {
    case fuel, charge

    /// Gleiche Regel wie `functions/mobility-category.js`: Verbrenner tanken, alles andere lädt.
    static func matching(_ category: VehicleCategory) -> NearbyMode {
        let combustion: [VehicleCategory] = [.moped, .simson, .car, .zuendapp, .hercules, .kreidler, .honda]
        return combustion.contains(category) ? .fuel : .charge
    }

    /// Vorauswahl nach dem aktiven Fahrzeug der Garage; ohne Fahrzeug wie bisher die Tankstellen.
    static func preferred() async -> NearbyMode {
        guard let uid = Auth.auth().currentUser?.uid else { return .fuel }
        let garage = GarageRepository()
        var vehicles = await garage.cachedScooters(ownerUid: uid)
        if vehicles.isEmpty { vehicles = (try? await garage.getScooters(ownerUid: uid)) ?? [] }
        guard let active = vehicles.first(where: { $0.isSelected }) else { return .fuel }
        return matching(active.vehicleCategory)
    }
}

struct ChargingStation: Identifiable {
    let id: String
    let name: String
    let address: String
    let coordinate: CLLocationCoordinate2D
    /// Meter Luftlinie.
    let distance: Double
    var operatorName = ""
    /// „Schuko“, „Type 2“, „CCS“, „CHAdeMO“; leer, wenn die Quelle nichts nennt.
    var connectors: [String] = []
    /// Höchste Leistung je Stecker in kW, soweit bekannt.
    var outputs: [String: Double] = [:]
    var powerKw: Double?
    var isFree = false
    /// Preisangabe im Wortlaut der Quelle; nie berechnet oder geschätzt.
    var priceNote = ""
}

@MainActor final class ChargingStationsModel: ObservableObject {
    static let knownConnectors = ["Schuko", "Type 2", "CCS", "CHAdeMO"]

    @Published var stations: [ChargingStation] = []
    /// `nil` = alle Stecker.
    @Published var connector: String?
    @Published var failure: String?
    /// Hinweis über den Treffern (Datenquelle gestört).
    @Published var hint: String?
    @Published var busy = false
    @Published var searched = false
    @Published var attribution = ""
    private let location = CurrentLocationOnce()

    var availableConnectors: [String] {
        Self.knownConnectors.filter { key in stations.contains { $0.connectors.contains(key) } }
    }

    /// Nach Entfernung; mit gewähltem Stecker nur Säulen, bei denen er eingetragen ist.
    var visible: [ChargingStation] {
        stations
            .filter { station in connector.map { station.connectors.contains($0) } ?? true }
            .sorted { $0.distance < $1.distance }
    }

    func load() {
        guard !busy else { return }
        busy = true; failure = nil; hint = nil
        Task {
            defer { busy = false; searched = true }
            guard let here = await location.fetch() else {
                failure = featureText("Dein Standort ist nicht verfügbar. Prüfe die Standortfreigabe in den iPhone-Einstellungen.", "Your location is unavailable. Check location access in iPhone settings.")
                return
            }
            await search(around: here)
        }
    }

    private func search(around here: CLLocation) async {
        func distance(_ coordinate: CLLocationCoordinate2D) -> Double {
            CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: here)
        }
        let call = Functions.functions(region: "europe-west3").httpsCallable("getMobilityStations")
        let payload: [String: Any] = ["latitude": here.coordinate.latitude, "longitude": here.coordinate.longitude, "kind": "charge", "connector": "any"]
        let result = try? await call.call(payload)
        let response = result?.data as? [String: Any] ?? [:]
        let found: [ChargingStation] = response.featureRows("stations").compactMap { row in
            guard let lat = (row["latitude"] as? NSNumber)?.doubleValue, let lon = (row["longitude"] as? NSNumber)?.doubleValue else { return nil }
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return ChargingStation(
                id: row.featureString("id"), name: row.featureString("name"), address: row.featureString("address"),
                coordinate: point, distance: distance(point), operatorName: row.featureString("operator"),
                connectors: row["connections"] as? [String] ?? [],
                outputs: row.featureRecord("outputs").compactMapValues { ($0 as? NSNumber)?.doubleValue },
                powerKw: (row["powerKw"] as? NSNumber)?.doubleValue,
                isFree: row.featureBool("free"), priceNote: row.featureString("priceNote"))
        }
        if !found.isEmpty {
            show(found, attribution: response.featureBool("liveData")
                 ? response.featureString("attribution")
                 : featureText("© OpenStreetMap-Mitwirkende (ODbL)", "© OpenStreetMap contributors (ODbL)"))
            return
        }
        if result == nil {
            hint = featureText("Die Ladesäulen-Daten sind gerade nicht erreichbar. Du siehst nur Orte aus Apple Karten, ohne Stecker und Leistung.",
                               "Charger data cannot be reached right now. You only see places from Apple Maps, without plugs and power.")
        }
        // Ohne Server-Treffer bleibt die Suche über Apple Karten (ohne Leistung und Stecker).
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = featureText("Ladestation", "EV charging station")
        request.region = MKCoordinateRegion(center: here.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15))
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.evCharger])
        do {
            let search = try await MKLocalSearch(request: request).start()
            let places = search.mapItems.prefix(30).enumerated().map { index, item -> ChargingStation in
                let mark = item.placemark
                return ChargingStation(
                    id: "apple-\(index)", name: item.name ?? featureText("Ladesäule", "Charger"),
                    address: [mark.thoroughfare, mark.subThoroughfare, mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " "),
                    coordinate: mark.coordinate, distance: distance(mark.coordinate))
            }
            show(places, attribution: featureText("Orte: Apple Karten", "Places: Apple Maps"))
        } catch let error as MKError where error.code == .placemarkNotFound {
            show([], attribution: "")
        } catch {
            failure = featureText("Die Suche konnte nicht geladen werden. Bitte erneut versuchen.", "Search could not load. Please try again.")
        }
    }

    private func show(_ list: [ChargingStation], attribution text: String) {
        stations = list
        attribution = text
        if let connector, !availableConnectors.contains(connector) { self.connector = nil }
    }
}
