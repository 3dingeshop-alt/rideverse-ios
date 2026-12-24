import CoreLocation

/// Streckenform für die Teilen-Karte. Schützt den Wohnort: Alles im Umkreis von Start und Ziel und in der privaten Zone
/// wird weggelassen. Die Karte zeigt weder Koordinaten noch eine Landkarte.
enum RideShareRoute {
    /// Umkreis um Start und Ziel, der nie gezeichnet wird.
    static let hiddenRadius: CLLocationDistance = 300

    /// Sichtbare Abschnitte; Lücken bleiben Lücken und werden nicht verbunden.
    static func visibleSegments(_ route: [[Double]], zoneCenter: CLLocationCoordinate2D?, zoneRadius: Double) -> [[CLLocationCoordinate2D]] {
        let points = route.filter { $0.count == 2 }.map { CLLocation(latitude: $0[0], longitude: $0[1]) }
        guard let start = points.first, let end = points.last else { return [] }
        let zone = zoneCenter.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        var segments: [[CLLocationCoordinate2D]] = [[]]
        for point in points {
            let inZone = zone.map { point.distance(from: $0) <= max(zoneRadius, hiddenRadius) } ?? false
            if inZone || point.distance(from: start) <= hiddenRadius || point.distance(from: end) <= hiddenRadius {
                if !segments[segments.count - 1].isEmpty { segments.append([]) }
            } else {
                segments[segments.count - 1].append(point.coordinate)
            }
        }
        return segments.filter { $0.count > 1 }
    }
}
