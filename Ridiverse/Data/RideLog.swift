import Foundation

/// Eine abgeschlossene Fahrt. Bleibt nur auf dem Gerät; der Server bekommt weiterhin nur die bisherige Zusammenfassung.
struct RideRecord: Equatable {
    let startedAt: Date
    let durationSeconds: Double
    let distanceMeters: Double
    let maxSpeedMps: Double
    var averageSpeedMps: Double { durationSeconds > 0 ? distanceMeters / durationSeconds : 0 }
}

/// Zeilenformat „start|dauer|strecke|max“, neueste zuerst, höchstens `limit` Fahrten (gleiches Format wie Android `RideLogCodec`).
enum RideLog {
    static let limit = 50
    private static let minDistance = 100.0
    private static let key = "rideverse.rideLog"

    static func encode(_ rides: [RideRecord]) -> String {
        rides.prefix(limit).map { "\(Int64($0.startedAt.timeIntervalSince1970 * 1000))|\($0.durationSeconds)|\($0.distanceMeters)|\($0.maxSpeedMps)" }.joined(separator: "\n")
    }

    static func decode(_ text: String) -> [RideRecord] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let p = line.split(separator: "|", omittingEmptySubsequences: false)
            guard p.count == 4, let start = Int64(p[0]), let duration = Double(p[1]), let distance = Double(p[2]), let max = Double(p[3]) else { return nil }
            return RideRecord(startedAt: Date(timeIntervalSince1970: Double(start) / 1000), durationSeconds: duration, distanceMeters: distance, maxSpeedMps: max)
        }
    }

    static func load() -> [RideRecord] { decode(UserDefaults.standard.string(forKey: key) ?? "") }

    /// Sehr kurze Fahrten (z. B. versehentlicher Start) werden nicht gespeichert.
    static func add(_ record: RideRecord) {
        guard record.distanceMeters >= minDistance, record.durationSeconds > 0 else { return }
        UserDefaults.standard.set(encode(([record] + load()).prefix(limit).map { $0 }), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
