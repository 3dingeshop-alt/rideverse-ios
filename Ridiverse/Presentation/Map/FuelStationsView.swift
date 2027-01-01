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
    /// Steht auf der Seite, solange nichts gefunden werden konnte.
    @Published var problem: String?
    /// Hinweis über den Treffern (z. B. Preisdienst gestört).
    @Published var hint: String?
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
        busy = true; message = nil; problem = nil
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: location.requestLocation()
        default:
            busy = false
            fail(Self.deniedText)
        }
    }

    private static var deniedText: String {
        featureText("Bitte erlaube den Standort in den iPhone-Einstellungen, um deine Umgebung zu suchen.", "Allow location in iPhone settings to search nearby.")
    }

    /// Ohne Treffer bleibt der Grund auf der Seite stehen, sonst genügt ein kurzer Hinweis.
    private func fail(_ text: String) { if stations.isEmpty { problem = text } else { message = text } }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.busy else { return }
            if [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) { manager.requestLocation() }
            else if [.denied, .restricted].contains(manager.authorizationStatus) { self.busy = false; self.fail(Self.deniedText) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.busy = false
            self.fail(featureText("Dein Standort ist gerade nicht verfügbar. Bitte erneut versuchen.", "Your location is unavailable. Please try again."))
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
            hint = nil
            attribution = response?.featureString("attribution") ?? ""
            return
        }
        hint = response == nil
            ? featureText("Der Preisdienst ist gerade nicht erreichbar. Du siehst nur Orte aus Apple Karten, ohne Preise.", "The price service cannot be reached right now. You only see places from Apple Maps, without prices.")
            : featureText("Für deine Umgebung gibt es gerade keine Preise. Du siehst Orte aus Apple Karten.", "There are no prices for your area right now. You see places from Apple Maps.")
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
        } catch let error as MKError where error.code == .placemarkNotFound {
            stations = []
        } catch {
            fail(featureText("Die Suche konnte nicht geladen werden. Bitte erneut versuchen.", "Search could not load. Please try again."))
        }
    }
}

/// Hinweis über den Treffern, warum gerade weniger zu sehen ist als sonst.
struct StationHint: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "info.circle").font(.footnote).foregroundColor(AppColor.warning)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, RVSpacing.l)
    }
}

/// Tanken und Laden in der Nähe. Vorauswahl nach dem aktiven Fahrzeug; Tankstellen: Sorte antippen,
/// die Empfehlung groß oben mit Route-Knopf, darunter die Rangliste.
struct FuelStationsView: View {
    @StateObject private var vm = FuelStationsModel()
    @StateObject private var charging = ChargingStationsModel()
    /// `nil`, bis die Vorauswahl aus der Garage feststeht.
    @State private var mode: NearbyMode?

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.m) {
                modePicker
                switch mode {
                case .some(.fuel): fuelContent
                case .some(.charge): ChargingStationsView(vm: charging)
                case .none: ProgressView().tint(AppColor.accent).padding(RVSpacing.xxxl)
                }
            }.padding(.vertical, RVSpacing.m)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Tanken & Laden", "Fuel & charging")).navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if mode == .charge { charging.load() } else { vm.load() }
        }
        .task {
            guard mode == nil else { return }
            let preset = await NearbyMode.preferred()
            // Wer inzwischen selbst umgeschaltet hat, behält seine Wahl.
            if mode == nil { mode = preset }
        }
        .task(id: mode) {
            if mode == .fuel && !vm.searched { vm.load() }
            if mode == .charge && !charging.searched { charging.load() }
        }
        .toast($vm.message)
    }

    private var modePicker: some View {
        Picker("", selection: Binding<NearbyMode?>(get: { mode }, set: { mode = $0 })) {
            Text(featureText("Tanken", "Fuel")).tag(NearbyMode?.some(.fuel))
            Text(featureText("Laden", "Charging")).tag(NearbyMode?.some(.charge))
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, RVSpacing.l)
    }

    @ViewBuilder private var fuelContent: some View {
        fuelChips
        if vm.busy {
            VStack(spacing: RVSpacing.m) {
                ProgressView().tint(AppColor.accent)
                Text(featureText("Suche Tankstellen in deiner Nähe …", "Finding stations near you …"))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.xxxl)
        }
        if let problem = vm.problem, !vm.busy {
            VStack(spacing: RVSpacing.m) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundColor(AppColor.textSecondary)
                Text(problem).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                Button(featureText("Erneut suchen", "Search again")) { vm.load() }.foregroundColor(AppColor.accent)
            }
            .padding(RVSpacing.xl)
        } else if vm.searched && vm.stations.isEmpty && !vm.busy {
            VStack(spacing: RVSpacing.m) {
                Image(systemName: "fuelpump").font(.largeTitle).foregroundColor(AppColor.textSecondary)
                Text(featureText("Keine Stationen in deiner Nähe gefunden.", "No nearby stations found."))
                    .foregroundColor(AppColor.textSecondary)
                Button(featureText("Erneut suchen", "Search again")) { vm.load() }.foregroundColor(AppColor.accent)
            }
            .padding(RVSpacing.xl)
        }
        if !vm.stations.isEmpty {
            if let hint = vm.hint { StationHint(text: hint) }
            results
        }
    }

    private var fuelChips: some View {
        HStack(spacing: RVSpacing.s) {
            fuelChip("e5", "Super E5", icon: "fuelpump.fill")
            fuelChip("e10", "E10", icon: "leaf.fill")
            fuelChip("diesel", "Diesel", icon: "drop.fill")
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private func fuelChip(_ key: String, _ title: String, icon: String) -> some View {
        let selected = vm.fuel == key
        return Button {
            RVHaptic.light()
            vm.fuel = key
        } label: {
            VStack(spacing: RVSpacing.xs) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.footnote.weight(.heavy))
            }
            .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(selected ? AppColor.pulse : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var results: some View {
        let list = vm.sorted
        if let best = list.first {
            hero(best)
            quickPicks(list)
            if list.count > 1 {
                RVSectionHeader(title: featureText("Weitere in der Nähe", "More nearby"))
                RVGroup {
                    ForEach(Array(list.dropFirst().enumerated()), id: \.element.id) { index, station in
                        if index > 0 { RVDivider(inset: RVSpacing.l) }
                        Button { open(station) } label: { row(station, rank: index + 2, best: best) }.buttonStyle(RVPressStyle(scale: 0.98))
                    }
                }
            }
            Text(vm.attribution).font(.caption).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
            Text(featureText("Empfehlung = Preis und Entfernung zusammen. Antippen startet die Route in Apple Karten.", "Recommendation combines price and distance. Tap to get directions in Apple Maps."))
                .font(.caption).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l)
        }
    }

    private func hero(_ station: FuelStation) -> some View {
        let priced = station.prices[vm.fuel] != nil
        return VStack(spacing: RVSpacing.m) {
            HStack {
                RVBadge(text: priced ? featureText("Empfehlung", "Recommended") : featureText("Am nächsten", "Closest"))
                Spacer()
                openState(station)
            }
            PriceBoard(price: station.prices[vm.fuel], highlighted: priced)
                .scaleEffect(1.5)
                .frame(height: 64)
            VStack(spacing: 2) {
                Text(station.name).font(.title3.weight(.heavy)).multilineTextAlignment(.center).lineLimit(2)
                Text(station.address).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                Text(distanceText(station)).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
            }
            Button { open(station) } label: {
                Label(featureText("Route starten", "Start route"), systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
            .buttonStyle(RVPressStyle())
        }
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous).stroke(AppColor.pulse.opacity(0.5), lineWidth: 1).allowsHitTesting(false))
        .padding(.horizontal, RVSpacing.l)
    }

    /// Zwei Abkürzungen: der billigste und der nächste (ohne geschlossene Stationen).
    private func quickPicks(_ list: [FuelStation]) -> some View {
        let usable = list.filter { $0.isOpen != false }
        let cheapest = usable.filter { $0.prices[vm.fuel] != nil }.min { ($0.prices[vm.fuel] ?? 0) < ($1.prices[vm.fuel] ?? 0) }
        let nearest = usable.min { $0.distance < $1.distance }
        return HStack(spacing: RVSpacing.s) {
            if let cheapest { pick(featureText("Günstigster", "Cheapest"), icon: "eurosign.circle.fill", station: cheapest, value: priceText(cheapest)) }
            if let nearest { pick(featureText("Nächster", "Closest"), icon: "location.circle.fill", station: nearest, value: distanceText(nearest)) }
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private func pick(_ title: String, icon: String, station: FuelStation, value: String) -> some View {
        Button { open(station) } label: {
            HStack(spacing: RVSpacing.s) {
                RVIconTile(icon: icon, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption).foregroundColor(AppColor.textSecondary)
                    Text(value).font(.subheadline.weight(.heavy)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                    Text(station.name).font(.caption2).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(RVSpacing.m)
            .frame(maxWidth: .infinity)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle())
    }

    private func row(_ station: FuelStation, rank: Int, best: FuelStation) -> some View {
        HStack(spacing: RVSpacing.m) {
            Text("\(rank)").font(.footnote.weight(.heavy)).foregroundColor(AppColor.textSecondary)
                .frame(width: 26, height: 26)
                .background(AppColor.surfaceRaised, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(station.name).font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(station.address).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                HStack(spacing: RVSpacing.s) {
                    Text(distanceText(station)).foregroundColor(AppColor.textSecondary)
                    openState(station)
                }.font(.caption)
            }
            Spacer(minLength: RVSpacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                PriceBoard(price: station.prices[vm.fuel])
                if let price = station.prices[vm.fuel], let base = best.prices[vm.fuel], abs(price - base) >= 0.005 {
                    Text(String(format: "%+.0f ct", (price - base) * 100))
                        .font(.caption2.weight(.bold))
                        .foregroundColor(price > base ? AppColor.warning : AppColor.success)
                }
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m).contentShape(Rectangle())
    }

    @ViewBuilder private func openState(_ station: FuelStation) -> some View {
        if let open = station.isOpen {
            Text(open ? featureText("geöffnet", "open") : featureText("geschlossen", "closed"))
                .font(.caption.weight(.semibold))
                .foregroundColor(open ? AppColor.success : AppColor.error)
        }
    }

    private func distanceText(_ station: FuelStation) -> String { String(format: "%.1f km", locale: rvLocale, station.distance / 1000) }

    private func priceText(_ station: FuelStation) -> String {
        guard let price = station.prices[vm.fuel] else { return "-" }
        return String(format: "%.3f €", locale: rvLocale, price)
    }

    private func open(_ station: FuelStation) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: station.coordinate))
        item.name = station.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
