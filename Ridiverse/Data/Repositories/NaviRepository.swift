import CoreLocation
import FirebaseFunctions

struct NaviRoute {
    let points: [CLLocationCoordinate2D]
    let distanceMeters: Double
    let seconds: Double
    let attribution: String
}

struct NaviError: LocalizedError {
    let reason: String

    var errorDescription: String? {
        switch reason {
        case "TOO_FAR": return featureText("Das Ziel ist zu weit weg (höchstens 120 km).", "That destination is too far (120 km at most).")
        case "NO_ROUTE": return featureText("Dorthin wurde kein Weg gefunden.", "No route found to that place.")
        case "RATE_LIMIT": return featureText("Zu viele Versuche. Bitte warte einen Moment.", "Too many attempts. Please wait a moment.")
        default: return featureText("Das Navi ist gerade nicht erreichbar. Versuche es später oder nutze Apple Karten.", "Navigation is unavailable right now. Try again later or use Apple Maps.")
        }
    }
}

/// Strecke vom Server (`planScooterRoute`); Start und Ziel werden dort nicht gespeichert.
struct NaviRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, avoidMainRoads: Bool) async throws -> NaviRoute {
        do {
            let result = try await functions.httpsCallable("planScooterRoute").call([
                "from": ["latitude": from.latitude, "longitude": from.longitude],
                "to": ["latitude": to.latitude, "longitude": to.longitude],
                "avoidMainRoads": avoidMainRoads,
            ])
            let data = result.data as? [String: Any] ?? [:]
            let points = Self.decode(data["shape"] as? String ?? "")
            guard points.count > 1 else { throw NaviError(reason: "NO_ROUTE") }
            return NaviRoute(points: points, distanceMeters: (data["distanceMeters"] as? NSNumber)?.doubleValue ?? 0,
                             seconds: (data["seconds"] as? NSNumber)?.doubleValue ?? 0, attribution: data["attribution"] as? String ?? "")
        } catch let error as NaviError {
            throw error
        } catch {
            throw NaviError(reason: CallableFailure(error).reason)
        }
    }

    /// Valhalla-Polylinie mit sechs Nachkommastellen.
    static func decode(_ text: String) -> [CLLocationCoordinate2D] {
        var bytes = text.utf8.makeIterator()
        func next() -> Int? {
            var result = 0, shift = 0
            while let byte = bytes.next() {
                let value = Int(byte) - 63
                result |= (value & 0x1f) << shift
                shift += 5
                if value < 0x20 { return (result & 1) != 0 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }
        var lat = 0, lon = 0
        var points: [CLLocationCoordinate2D] = []
        while let dLat = next(), let dLon = next() {
            lat += dLat
            lon += dLon
            points.append(CLLocationCoordinate2D(latitude: Double(lat) / 1_000_000, longitude: Double(lon) / 1_000_000))
        }
        return points
    }
}
