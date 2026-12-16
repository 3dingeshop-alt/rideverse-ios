import SwiftUI
import CoreLocation
import MapKit
import FirebaseAuth

struct MobilityStation:Identifiable {
    let id:String
    let name:String
    let address:String
    let coordinate:CLLocationCoordinate2D
    let detail:String
    var prices:[String:Double]=[:]
    var distance:Double=0
}
@MainActor final class MobilityViewModel:NSObject,ObservableObject,CLLocationManagerDelegate {
    @Published var stations:[MobilityStation]=[]
    @Published var message:String?
    @Published var busy=false
    @Published var attribution=""
    @Published var vehicle=""
    @Published var electric=true
    @Published var fuelType="e5"
    @Published var cheapestFirst=false
    var hasPrices:Bool {!electric && stations.contains {!$0.prices.isEmpty}}
    /// Nach Entfernung oder nach Preis der gewählten Sorte; Stationen ohne Preis stehen hinten.
    var sorted:[MobilityStation] {
        guard hasPrices && cheapestFirst else {return stations.sorted {$0.distance<$1.distance}}
        return stations.sorted {($0.prices[fuelType] ?? .infinity,$0.distance)<($1.prices[fuelType] ?? .infinity,$1.distance)}
    }
    @Published var searched=false
    @Published var region=MKCoordinateRegion(center:CLLocationCoordinate2D(latitude:51.1657,longitude:10.4515),span:MKCoordinateSpan(latitudeDelta:5,longitudeDelta:5))
    private let location=CLLocationManager()
    private let api=SafetyViewModel()
    private var search:MKLocalSearch?
    private var garageElectric:Bool?
    private var task:Task<Void,Never>?
    override init() {super.init();location.delegate=self;location.desiredAccuracy=kCLLocationAccuracyHundredMeters}
    func configure() async {
        guard let uid=Auth.auth().currentUser?.uid,let vehicles=try? await GarageRepository().getScooters(ownerUid:uid),let selected=vehicles.first(where:{$0.isSelected}) ?? vehicles.first else {return}
        electric = !["MOPED","SIMSON","CAR"].contains(selected.vehicleCategory.rawValue)
        garageElectric=electric
        vehicle=selected.brand+" "+selected.model
    }
    func load() {
        guard !busy else {return};busy=true;message=nil
        switch location.authorizationStatus {
        case .notDetermined:location.requestWhenInUseAuthorization()
        case .authorizedAlways,.authorizedWhenInUse:location.requestLocation()
        default:busy=false;message=featureText("Bitte erlaube den Standort in den iPhone-Einstellungen, um deine Umgebung zu suchen.","Allow location in iPhone settings to search nearby.")
        }
    }
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        guard busy else {return}
        if [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus) {manager.requestLocation()}
        else if [.denied,.restricted].contains(manager.authorizationStatus) {busy=false}
    }
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {busy=false;message=featureText("Dein Standort ist gerade nicht verfügbar. Bitte erneut versuchen.","Your location is unavailable. Please try again.")}
    func locationManager(_ manager:CLLocationManager,didUpdateLocations values:[CLLocation]) {
        guard let value=values.last,value.horizontalAccuracy>=0,abs(value.timestamp.timeIntervalSinceNow)<120 else {busy=false;return}
        manager.stopUpdatingLocation();task?.cancel()
        task=Task {
            defer {busy=false}
            do {
                let request=MKLocalSearch.Request()
                request.naturalLanguageQuery=electric ? featureText("Ladestation","EV charging station") : featureText("Tankstelle","petrol station")
                request.region=MKCoordinateRegion(center:value.coordinate,span:MKCoordinateSpan(latitudeDelta:0.15,longitudeDelta:0.15))
                request.resultTypes = .pointOfInterest
                let search=MKLocalSearch(request:request);self.search=search
                let result=try await search.start();try Task.checkCancellation()
                stations=result.mapItems.prefix(30).enumerated().map {index,item in
                    let mark=item.placemark
                    return MobilityStation(id:"apple-\(index)",name:item.name ?? "Station",address:[mark.thoroughfare,mark.subThoroughfare,mark.postalCode,mark.locality].compactMap{$0}.joined(separator:" "),coordinate:mark.coordinate,detail:electric ? featureText("Anschluss und Zugang vor Ort prüfen.","Check connector compatibility and access.") : featureText("Aktuelle Kraftstoffpreise vor Ort prüfen.","Check current fuel prices at the station."),distance:CLLocation(latitude:mark.coordinate.latitude,longitude:mark.coordinate.longitude).distance(from:value))
                }
                region=request.region;attribution=featureText("Orte: Apple Karten · Keine Live-Preise oder Belegungszusage","Places: Apple Maps · No live prices or availability guarantee");searched=true
                // Price/connector providers enrich results when configured. Their absence never blocks the native map.
                if let result=try? await api.call("getMobilityStations",["latitude":value.coordinate.latitude,"longitude":value.coordinate.longitude,"kind":electric ? "charge" : "fuel"]),result.featureBool("providerConfigured"),result.featureBool("electric")==electric {
                    try Task.checkCancellation()
                    let enriched=result.featureRows("stations").compactMap {data->MobilityStation? in
                        guard let lat=data["latitude"] as? Double,let lon=data["longitude"] as? Double else {return nil}
                        let prices=data.featureRecord("prices")
                        let detail=prices.isEmpty ? (data["connections"] as? [String] ?? []).joined(separator:", ") : ["e5","e10","diesel"].compactMap {key->String? in guard let number=prices[key] as? NSNumber else {return nil};return "\(key.uppercased()): \(String(format:"%.3f €",number.doubleValue))"}.joined(separator:" · ")
                        let values=Dictionary(uniqueKeysWithValues:["e5","e10","diesel"].compactMap {key->(String,Double)? in (prices[key] as? NSNumber).map {(key,$0.doubleValue)}})
                        return MobilityStation(id:data.featureString("id"),name:data.featureString("name"),address:data.featureString("address"),coordinate:CLLocationCoordinate2D(latitude:lat,longitude:lon),detail:detail,prices:values,distance:CLLocation(latitude:lat,longitude:lon).distance(from:value))
                    }
                    // Ohne Preis-Anbieter bleibt alles wie bisher. Sobald der Server Preise liefert, schaltet die Ansicht ohne App-Update um.
                    if !enriched.isEmpty && (electric==garageElectric || enriched.contains {!$0.prices.isEmpty}) {stations=enriched;attribution=result.featureString("attribution")}
                }
            } catch is CancellationError {} catch {message=featureText("Die Kartensuche konnte nicht geladen werden. Bitte erneut versuchen.","Map search could not load. Please try again.")}
        }
    }
    func cancel() {task?.cancel();task=nil;search?.cancel();location.stopUpdatingLocation();busy=false}
}
struct MobilityMapView:View {
    @StateObject private var vm=MobilityViewModel()
    @State private var consent=false
    var body:some View {
        ScrollView {VStack(alignment:.leading,spacing:18) {
            if !vm.vehicle.isEmpty {Label(vm.vehicle,systemImage:"bicycle").font(.subheadline).foregroundColor(AppColor.textSecondary)}
            Picker(featureText("Stationen","Stations"),selection:$vm.electric) {Text(featureText("Tankstellen","Fuel")).tag(false);Text(featureText("Laden","Charging")).tag(true)}.pickerStyle(.segmented).disabled(vm.busy)
            if !consent {Text(featureText("Die Umgebungssuche verwendet deinen Standort und Apple Karten. Eine passende Steckdose und freien Zugang bitte vor Ort prüfen.","Nearby search uses your location and Apple Maps. Check socket compatibility and access before charging.")).font(.subheadline).foregroundColor(AppColor.textSecondary)}
            Button {consent=true;vm.load()} label: {Label(vm.busy ? featureText("Suche läuft …","Searching …") : featureText("In meiner Nähe suchen","Search nearby"),systemImage:"location.fill")}.buttonStyle(SafetyPrimaryStyle()).disabled(vm.busy)
            if consent && vm.searched {
                Map(coordinateRegion:$vm.region,annotationItems:vm.stations) {station in MapAnnotation(coordinate:station.coordinate) {Image(systemName:vm.electric ? "bolt.circle.fill":"fuelpump.circle.fill").font(.title).foregroundColor(AppColor.accent).padding(5).background(.black,in:Circle())}}.frame(height:340).clipShape(RoundedRectangle(cornerRadius:20))
                Text(vm.attribution).font(.caption).foregroundColor(AppColor.textSecondary)
                if vm.stations.isEmpty {Text(featureText("Keine Stationen in deiner Nähe gefunden.","No nearby stations found."))}
                if vm.hasPrices {
                    Picker(featureText("Sortieren","Sort"),selection:$vm.cheapestFirst) {Text(featureText("Entfernung","Distance")).tag(false);Text(featureText("Günstigste","Cheapest")).tag(true)}.pickerStyle(.segmented)
                    Picker(featureText("Kraftstoff","Fuel type"),selection:$vm.fuelType) {Text("E5").tag("e5");Text("E10").tag("e10");Text("Diesel").tag("diesel")}.pickerStyle(.segmented)
                }
                ForEach(vm.sorted) {station in
                    FeatureCard(title:station.name) {
                        Text(String(format:"%.1f km",station.distance/1000)).font(.caption.weight(.bold)).foregroundColor(AppColor.accent)
                        Text(station.address).font(.subheadline).foregroundColor(AppColor.textSecondary)
                        Text(station.detail).font(.caption).foregroundColor(AppColor.textSecondary)
                        Button {let item=MKMapItem(placemark:MKPlacemark(coordinate:station.coordinate));item.name=station.name;item.openInMaps(launchOptions:nil)} label: {Label(featureText("In Karten öffnen","Open in Maps"),systemImage:"arrow.up.right")}.font(.subheadline.weight(.semibold)).frame(minHeight:40)
                    }
                }
            }
        }.padding(20)}.background(AppColor.background).foregroundColor(AppColor.textPrimary).navigationTitle(featureText("In deiner Nähe","Nearby")).navigationBarTitleDisplayMode(.inline).task {await vm.configure()}.onDisappear {vm.cancel()}.toast($vm.message)
    }
}
