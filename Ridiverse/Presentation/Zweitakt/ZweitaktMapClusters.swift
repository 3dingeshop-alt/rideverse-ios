import Foundation

/// Termine einer Kartenzelle: ein einzelner Termin zeigt den Pin, mehrere eine Gruppe mit Zahl. Reine Rechenlogik ohne MapKit,
/// damit sie getrennt prüfbar bleibt (Spiegel zu Android `ZweitaktMapClusters.kt`).
struct ZweitaktPinCluster: Identifiable {
    let id: String
    let events: [ZweitaktEvent]
    let lat: Double
    let lng: Double
    var isGroup: Bool { events.count > 1 }
}

enum ZweitaktClustering {
    /// Gruppiert Termine mit Koordinaten in ein Raster aus Zellen der Kantenlänge `cellSize` (Grad). Je kleiner der Kartenausschnitt,
    /// desto kleiner die Zellen – beim Hineinzoomen lösen sich die Gruppen auf. Ohne Koordinaten fällt ein Termin weg.
    static func clusters(_ events: [ZweitaktEvent], cellSize: Double) -> [ZweitaktPinCluster] {
        let cell = max(cellSize, 0.0005)
        var groups: [String: [ZweitaktEvent]] = [:]
        for event in events {
            guard let lat = event.lat, let lng = event.lng else { continue }
            let key = "\(Int((lat / cell).rounded(.down))):\(Int((lng / cell).rounded(.down)))"
            groups[key, default: []].append(event)
        }
        return groups.map { (key, members) -> ZweitaktPinCluster in
            let lats = members.compactMap { $0.lat }, lngs = members.compactMap { $0.lng }
            return ZweitaktPinCluster(id: key + "#" + members.map { $0.id }.sorted().joined(separator: ","),
                                      events: members,
                                      lat: lats.reduce(0, +) / Double(max(lats.count, 1)),
                                      lng: lngs.reduce(0, +) / Double(max(lngs.count, 1)))
        }
        .sorted { $0.id < $1.id }
    }

    /// Kartenausschnitt in Grad Breite → Zellengröße: etwa acht Zellen über die Höhe der Karte, auf Zweierpotenzen gerundet.
    /// So ändern sich die Gruppen nur in Stufen und nicht bei jedem Bild des Zoomens (das hat die Karte flackern lassen).
    static func cellSize(latitudeDelta: Double) -> Double {
        guard latitudeDelta > 0 else { return 1 }
        return pow(2, (log2(latitudeDelta / 8)).rounded(.up))
    }
}
