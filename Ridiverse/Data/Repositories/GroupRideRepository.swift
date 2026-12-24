import Foundation
import CoreLocation
import FirebaseFunctions

/// Eine mitfahrende Person. Ohne Position: noch kein Standort, private Zone oder ich fahre selbst nicht mit.
struct GroupRider: Identifiable, Equatable {
    let id: String
    let username: String
    let name: String
    let avatarUrl: String?
    let latitude: Double?
    let longitude: Double?
    let capturedAt: Date?

    var displayName: String { name.isEmpty ? username : name }
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Stand der Gruppenfahrt laut Server. `riders` enthält nur die anderen.
struct GroupRide: Equatable {
    let joined: Bool
    let isStarter: Bool
    let endsAt: Date
    let riderCount: Int
    let riders: [GroupRider]
    let nextSync: TimeInterval

    /// nil, wenn keine Fahrt läuft.
    init?(data: [String: Any]) {
        guard data["active"] as? Bool == true else { return nil }
        func number(_ map: [String: Any], _ key: String) -> Double? { (map[key] as? NSNumber)?.doubleValue }
        joined = data["joined"] as? Bool ?? false
        isStarter = data["isStarter"] as? Bool ?? false
        endsAt = Date(timeIntervalSince1970: (number(data, "endsAt") ?? 0) / 1000)
        nextSync = min(120, max(10, (number(data, "nextSyncMs") ?? 15000) / 1000))
        let rows = data["riders"] as? [[String: Any]] ?? []
        riders = rows.compactMap { row in
            guard let uid = row["uid"] as? String, !uid.isEmpty else { return nil }
            return GroupRider(id: uid, username: row["username"] as? String ?? "", name: row["name"] as? String ?? "", avatarUrl: row["avatarUrl"] as? String,
                              latitude: number(row, "latitude"), longitude: number(row, "longitude"),
                              capturedAt: number(row, "capturedAt").map { Date(timeIntervalSince1970: $0 / 1000) })
        }
        riderCount = number(data, "riderCount").map { Int($0) } ?? rows.count
    }
}

/// Fehler der Gruppenfahrt mit verständlichem Text (`details.reason` vom Server).
struct GroupRideError: LocalizedError {
    let reason: String

    var errorDescription: String? {
        switch reason {
        case "NOT_MEMBER": return featureText("Du bist nicht (mehr) Mitglied dieser Gruppe.", "You are no longer a member of this group.")
        case "AGE": return featureText("Die Gruppenfahrt gibt es ab 14 Jahren.", "Group rides are available from age 14.")
        case "RIDE_ENDED": return featureText("Die Gruppenfahrt ist schon zu Ende.", "The group ride has already ended.")
        case "RIDE_FULL": return featureText("Es können höchstens 20 Personen mitfahren.", "At most 20 people can join.")
        case "NOT_STARTER": return featureText("Nur wer die Fahrt gestartet hat, kann sie für alle beenden.", "Only the person who started the ride can end it for everyone.")
        case "RATE_LIMIT": return featureText("Zu viele Versuche. Bitte warte einen Moment.", "Too many attempts. Please wait a moment.")
        default: return featureText("Die Gruppenfahrt ist gerade nicht erreichbar. Bitte versuche es erneut.", "The group ride is not available right now. Please try again.")
        }
    }
}

/// Zugriff auf die Callables aus `group-ride.js`. Kein Firestore-Zugriff.
final class GroupRideRepository {
    static let shared = GroupRideRepository()
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    func ride(groupId: String) async throws -> GroupRide? { try await call("getGroupRide", ["groupId": groupId]) }

    /// Nur nach ausdrücklicher Zustimmung aufrufen. `start`: neue Fahrt beginnen, falls noch keine läuft.
    func join(groupId: String, start: Bool) async throws -> GroupRide? {
        try await call("joinGroupRide", ["groupId": groupId, "start": start, "confirmed": true])
    }

    /// `hidden`: eigene Position beim Server entfernen (private Zone). Ohne `location` bleibt die letzte bis zum Ablauf stehen.
    func sync(groupId: String, location: CLLocation?, hidden: Bool) async throws -> GroupRide? {
        var data: [String: Any] = ["groupId": groupId, "hidden": hidden]
        if let location, !hidden {
            data["location"] = ["latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
                                "accuracy": location.horizontalAccuracy, "capturedAt": location.timestamp.timeIntervalSince1970 * 1000]
        }
        return try await call("syncGroupRide", data)
    }

    func leave(groupId: String, endForAll: Bool) async throws {
        _ = try await call("leaveGroupRide", ["groupId": groupId, "endForAll": endForAll])
    }

    private func call(_ name: String, _ data: [String: Any]) async throws -> GroupRide? {
        do {
            let result = try await functions.httpsCallable(name).call(data)
            return GroupRide(data: result.data as? [String: Any] ?? [:])
        } catch {
            throw GroupRideError(reason: CallableFailure(error).reason)
        }
    }
}
