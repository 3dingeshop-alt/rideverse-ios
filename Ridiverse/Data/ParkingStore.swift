import Foundation
import FirebaseAuth

struct ParkingSpot: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    /// Ungenauigkeit der Ortung in Metern.
    let accuracy: Double
    let savedAt: Date
}

/// Gemerkter Parkplatz: nur auf diesem Gerät, je Konto, nie übertragen.
enum ParkingStore {
    private static var key: String { "rideverse.parking.\(Auth.auth().currentUser?.uid ?? "guest")" }

    static func load() -> ParkingSpot? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ParkingSpot.self, from: $0) }
    }

    static func save(_ spot: ParkingSpot) {
        if let data = try? JSONEncoder().encode(spot) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func delete() { UserDefaults.standard.removeObject(forKey: key) }
}
