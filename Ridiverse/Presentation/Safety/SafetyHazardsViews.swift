import SwiftUI
import MapKit
import CoreLocation
import FirebaseFunctions

/// Kategorien der Meldungen (Schlüssel = Server).
let hazardCategories = ["ACCIDENT", "POLICE", "AMBULANCE", "FIRE", "TOW", "OBSTACLE", "ROAD_CLOSED"]

func hazardLabel(_ category: String) -> String {
    switch category {
    case "ACCIDENT": return featureText("Unfall", "Accident")
    case "POLICE": return featureText("Polizei", "Police")
    case "AMBULANCE": return featureText("Krankenwagen", "Ambulance")
    case "FIRE": return featureText("Feuerwehr", "Fire brigade")
    case "TOW": return featureText("Abschleppdienst", "Tow truck")
    case "OBSTACLE": return featureText("Hindernis", "Obstacle")
    case "ROAD_CLOSED": return featureText("Straße gesperrt", "Road closed")
    default: return category
    }
}

func hazardEmoji(_ category: String) -> String {
    ["ACCIDENT": "💥", "POLICE": "👮", "AMBULANCE": "🚑", "FIRE": "🚒", "TOW": "🛻", "OBSTACLE": "⚠️", "ROAD_CLOSED": "⛔"][category] ?? "•"
}

func hazardSymbol(_ category:String)->String {
    ["ACCIDENT":"car.side", "POLICE":"shield", "AMBULANCE":"cross.case", "FIRE":"flame", "TOW":"truck.box", "OBSTACLE":"exclamationmark.triangle", "ROAD_CLOSED":"nosign"][category] ?? "exclamationmark.triangle"
}

struct HazardPin: Identifiable {
    let id: String
    let category: String
    let coordinate: CLLocationCoordinate2D
    let distanceMeters: Double
    let createdAt: Double
    let confirmations: Int
}

@MainActor
final class HazardsModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var reports: [HazardPin] = []
    @Published var ownReports: [HazardPin] = []
    @Published var busy = false
    @Published var message: String?
    @Published var moving = false
    @Published var plusRequired = false
    private let functions = Functions.functions(region: "europe-west3")
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    /// Grenze wie auf dem Server: darüber gilt das Fahrzeug als fahrend.
    private let standingSpeed = 2.5

    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyBest }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in continuation?.resume(returning: locations.last); continuation = nil }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in continuation?.resume(returning: nil); continuation = nil }
    }

    private func fix() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization(); try? await Task.sleep(nanoseconds: 1_500_000_000) }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else { return nil }
        return await withCheckedContinuation { cont in continuation = cont; manager.requestLocation() }
    }

    /// Position und Geschwindigkeit: GPS-Geschwindigkeit oder aus zwei Messungen (~3 s) berechnet.
    private func positionWithSpeed() async -> (CLLocation, Double)? {
        guard let first = await fix() else { return nil }
        if first.speed >= 0 { return (first, first.speed) }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        guard let second = await fix() else { return (first, -1) }
        if second.speed >= 0 { return (second, second.speed) }
        let seconds = second.timestamp.timeIntervalSince(first.timestamp)
        return (second, seconds > 0.5 ? second.distance(from: first) / seconds : -1)
    }

    private func payload(_ location: CLLocation) -> [String: Any] {
        ["latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
         "accuracy": min(200, max(0, location.horizontalAccuracy)), "capturedAt": location.timestamp.timeIntervalSince1970 * 1000]
    }

    private func withPosition(_ action: (CLLocation, Double) async throws -> Void) async {
        guard !busy else { return }
        busy = true; message = nil; defer { busy = false }
        guard let measured = await positionWithSpeed() else {
            message = featureText("Für Meldungen wird dein Standort benötigt.", "Your location is required for reports."); return
        }
        let (location, speed) = measured
        moving = speed > standingSpeed
        if speed < 0 { message = featureText("Die aktuelle Geschwindigkeit ist unbekannt. Bitte kurz warten, bis GPS verfügbar ist.", "Current speed is unknown. Please wait for GPS."); return }
        if moving { message = featureText("Während der Fahrt gesperrt. Bitte zuerst sicher anhalten.", "Locked while riding. Please stop safely first."); return }
        do { try await action(location, speed) }
        catch let error as NSError where error.domain == FunctionsErrorDomain && FunctionsErrorCode(rawValue: error.code) == .permissionDenied { plusRequired = true }
        catch { message = error.localizedDescription }
    }

    private func fetch(_ location: CLLocation, _ speed: Double) async throws {
        let result = try await functions.httpsCallable("getHazardReports").call(["location": payload(location), "speedMps": speed]).data as? [String: Any] ?? [:]
        reports = (result["reports"] as? [[String: Any]] ?? []).compactMap { row in
            guard let lat = (row["latitude"] as? NSNumber)?.doubleValue, let lon = (row["longitude"] as? NSNumber)?.doubleValue else { return nil }
            return HazardPin(id: row["id"] as? String ?? UUID().uuidString, category: row["category"] as? String ?? "",
                             coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                             distanceMeters: (row["distanceMeters"] as? NSNumber)?.doubleValue ?? 0,
                             createdAt: (row["createdAt"] as? NSNumber)?.doubleValue ?? 0,
                             confirmations: (row["confirmations"] as? NSNumber)?.intValue ?? 1)
        }
        plusRequired = false
    }

    func loadOwn() async {
        do {
            let result=try await functions.httpsCallable("getOwnHazardReports").call().data as? [String:Any] ?? [:]
            ownReports=(result["reports"] as? [[String:Any]] ?? []).compactMap {row in
                guard let id=row["id"] as? String,let lat=row["latitude"] as? Double,let lon=row["longitude"] as? Double else{return nil}
                return HazardPin(id:id,category:row["category"] as? String ?? "",coordinate:CLLocationCoordinate2D(latitude:lat,longitude:lon),distanceMeters:0,createdAt:(row["createdAt"] as? NSNumber)?.doubleValue ?? 0,confirmations:(row["confirmations"] as? NSNumber)?.intValue ?? 1)
            }
        } catch {message=error.localizedDescription}
    }
    func deleteOwn(_ id:String) async {
        guard !busy else{return};busy=true;defer {busy=false}
        do {_=try await functions.httpsCallable("deleteHazardReport").call(["reportId":id]);await loadOwn();reports.removeAll {$0.id==id};message=featureText("Deine Meldung wurde gelöscht.","Your report was deleted.")}
        catch {message=error.localizedDescription}
    }
    func load() async { await withPosition { location, speed in try await self.fetch(location, speed) } }

    func submit(_ category: String) async {
        await withPosition { location, speed in
            let result = try await self.functions.httpsCallable("submitHazardReport").call(["category": category, "location": self.payload(location), "speedMps": speed]).data as? [String: Any] ?? [:]
            self.message = (result["merged"] as? Bool == true) ? featureText("Danke! Die bestehende Meldung wurde bestätigt.", "Thanks! The existing report was confirmed.")
                : featureText("Danke! Deine Meldung ist für 1–12 Stunden sichtbar.", "Thanks! Your report is visible for 1–12 hours.")
            await self.loadOwn()
            if !self.plusRequired { try? await self.fetch(location, speed) }
        }
    }
}

/// Meldungen (Kontrollen/Gefahren): Melden kostenlos für alle, Karte mit RideVerse Plus.
/// Beides nur im Stand – während der Fahrt gesperrt. Keine Push-Mitteilungen.
struct HazardsView: View {
    @StateObject private var model = HazardsModel()
    @State private var pending: String?
    @State private var pendingDelete: String?
    @State private var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 51.1, longitude: 10.4), span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8))
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FeatureCard(title: featureText("Meldungen", "Reports"),beta:true) {
                    Text(featureText("Melde Unfälle, Kontrollen und Gefahren für andere Fahrer. Melden ist kostenlos, die Karte gibt es mit RideVerse Plus. Beides geht nur im Stand – während der Fahrt ist es gesperrt.", "Report accidents, checks and hazards for other riders. Reporting is free, the map is part of RideVerse Plus. Both only work while stationary – locked while riding."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary)
                    if model.moving {
                        Text(featureText("Während der Fahrt gesperrt. Bitte zuerst sicher anhalten.", "Locked while riding. Please stop safely first."))
                            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error).padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading).background(AppColor.error.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(hazardCategories, id: \.self) { category in
                            Button { pending = category } label: {
                                VStack(spacing: 4) {
                                    Image(systemName:hazardSymbol(category)).font(.title2).foregroundColor(AppColor.accent)
                                    Text(hazardLabel(category)).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, minHeight: 72)
                                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain).disabled(model.busy)
                        }
                    }
                    if model.busy { ProgressView().tint(AppColor.accent) }
                    if let message = model.message { Text(message).font(.footnote) }
                }
                FeatureCard(title:featureText("Deine Meldungen","Your reports")) {
                    if model.ownReports.isEmpty {Text(featureText("Keine aktiven eigenen Meldungen.","No active reports of your own.")).font(.footnote).foregroundColor(AppColor.textSecondary)}
                    ForEach(model.ownReports) {pin in
                        HStack {
                            Image(systemName:hazardSymbol(pin.category)).foregroundColor(AppColor.accent)
                            VStack(alignment:.leading) {Text(hazardLabel(pin.category));Text(Date(timeIntervalSince1970:pin.createdAt/1000).formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundColor(AppColor.textSecondary)}
                            Spacer()
                            Button(role:.destructive) {pendingDelete=pin.id} label:{Image(systemName:"trash").frame(width:44,height:44)}.disabled(model.busy).accessibilityLabel(featureText("Meldung löschen","Delete report"))
                        }
                    }
                    Button(featureText("Eigene Meldungen aktualisieren","Refresh your reports")){Task {await model.loadOwn()}}.font(.caption).disabled(model.busy)
                }
                FeatureCard(title: featureText("Meldungen-Karte", "Reports map")) {
                    if model.plusRequired {
                        Text(featureText("Die Meldungen-Karte ist Teil von RideVerse Plus. Du findest Plus im Profil unter „Einstellungen und Verwaltung“.", "The reports map is part of RideVerse Plus. You can find Plus in your profile under “Settings and administration”."))
                            .font(.subheadline).foregroundColor(AppColor.textSecondary)
                    } else {
                        Map(coordinateRegion: $region, annotationItems: model.reports) { pin in
                            MapAnnotation(coordinate: pin.coordinate) {
                                Image(systemName:hazardSymbol(pin.category)).font(.title2).foregroundColor(AppColor.accent).padding(4).background(Color.black.opacity(0.55), in: Circle())
                            }
                        }
                        .frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        if model.reports.isEmpty {
                            Text(featureText("Keine aktuellen Meldungen im Umkreis von 25 km.", "No current reports within 25 km.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                        ForEach(model.reports.prefix(30)) { pin in
                            HStack(spacing: 10) {
                                Image(systemName:hazardSymbol(pin.category)).font(.headline).foregroundColor(AppColor.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hazardLabel(pin.category)).font(.subheadline.weight(.semibold))
                                    Text(String(format: "%.1f km · ", pin.distanceMeters / 1000) + Date(timeIntervalSince1970: pin.createdAt / 1000).formatted(.relative(presentation: .named)) + (pin.confirmations > 1 ? " · \(pin.confirmations)×" : ""))
                                        .font(.caption).foregroundColor(AppColor.textSecondary)
                                }
                            }
                        }
                    }
                    Button(featureText("Karte aktualisieren", "Refresh map")) { Task { await model.load(); fit() } }
                        .buttonStyle(SafetyPrimaryStyle()).disabled(model.busy)
                    Text(featureText("Meldungen können veraltet oder falsch sein. Keine Benachrichtigungen während der Fahrt.", "Reports can be outdated or wrong. No notifications while riding."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
            .padding(20)
        }
        .background(AppColor.background)
        .foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Meldungen", "Reports"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadOwn(); await model.load(); fit() }
        .confirmationDialog(featureText("Eigene Meldung löschen?","Delete your report?"),isPresented:Binding(get:{pendingDelete != nil},set:{if !$0 {pendingDelete=nil}}),titleVisibility:.visible) {
            Button(featureText("Löschen","Delete"),role:.destructive) {if let id=pendingDelete {pendingDelete=nil;Task {await model.deleteOwn(id);fit()}}}
            Button(featureText("Abbrechen","Cancel"),role:.cancel) {pendingDelete=nil}
        } message:{Text(featureText("Deine Meldung wird zurückgezogen. Bestätigungen anderer Personen bleiben erhalten.","Your report is withdrawn. Other people's confirmations remain."))}
        .confirmationDialog(pending.map { String(format: featureText("„%@“ melden?", "Report “%@”?"), hazardLabel($0)) } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button(featureText("Melden", "Report")) { if let category = pending { pending = nil; Task { await model.submit(category); fit() } } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { pending = nil }
        } message: {
            Text(featureText("Die Meldung wird an deinem aktuellen Standort gespeichert und ist für andere ohne deinen Namen sichtbar.", "The report is saved at your current location and shown to others without your name."))
        }
    }

    private func fit() {
        guard !model.reports.isEmpty else { return }
        let lats = model.reports.map(\.coordinate.latitude), lons = model.reports.map(\.coordinate.longitude)
        region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2),
                                    span: MKCoordinateSpan(latitudeDelta: max(0.03, (lats.max()! - lats.min()!) * 1.6), longitudeDelta: max(0.03, (lons.max()! - lons.min()!) * 1.6)))
    }
}
