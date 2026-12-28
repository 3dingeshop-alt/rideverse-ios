import Foundation

/// Eine abgeschlossene Fahrt. Bleibt nur auf dem Gerät; der Server bekommt weiterhin nur die bisherige Zusammenfassung.
struct RideRecord: Equatable {
    let startedAt: Date
    let durationSeconds: Double
    let distanceMeters: Double
    let maxSpeedMps: Double
    /// Gefahrene Strecke als [Breite, Länge]; bleibt nur auf dem Gerät. Leer bei älteren Fahrten.
    var route: [[Double]] = []
    var averageSpeedMps: Double { durationSeconds > 0 ? distanceMeters / durationSeconds : 0 }
}

/// Zeilenformat „start|dauer|strecke|max“, neueste zuerst, höchstens `limit` Fahrten (gleiches Format wie Android `RideLogCodec`).
enum RideLog {
    static let limit = 50
    private static let minDistance = 100.0
    private static let key = "rideverse.rideLog"

    static func encode(_ rides: [RideRecord]) -> String {
        rides.prefix(limit).map { ride in
            let base = "\(Int64(ride.startedAt.timeIntervalSince1970 * 1000))|\(ride.durationSeconds)|\(ride.distanceMeters)|\(ride.maxSpeedMps)"
            guard !ride.route.isEmpty else { return base }
            return base + "|" + ride.route.map { String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), $0[0], $0[1]) }.joined(separator: ";")
        }.joined(separator: "\n")
    }

    static func decode(_ text: String) -> [RideRecord] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let p = line.split(separator: "|", omittingEmptySubsequences: false)
            guard p.count == 4 || p.count == 5, let start = Int64(p[0]), let duration = Double(p[1]), let distance = Double(p[2]), let max = Double(p[3]) else { return nil }
            return RideRecord(startedAt: Date(timeIntervalSince1970: Double(start) / 1000), durationSeconds: duration, distanceMeters: distance, maxSpeedMps: max, route: p.count == 5 ? points(p[4]) : [])
        }
    }

    private static func points(_ text: Substring) -> [[Double]] {
        text.split(separator: ";").compactMap { pair in
            let values = pair.split(separator: ",").compactMap { Double($0) }
            return values.count == 2 ? values : nil
        }
    }

    static func load() -> [RideRecord] { decode(UserDefaults.standard.string(forKey: key) ?? "") }

    /// Sehr kurze Fahrten (z. B. versehentlicher Start) werden nicht gespeichert.
    static func add(_ record: RideRecord) {
        guard record.distanceMeters >= minDistance, record.durationSeconds > 0 else { return }
        RideProgressStore.sync() // ältere, noch nicht gezählte Fahrten zuerst – ohne Zuordnung zu einem Fahrzeug
        UserDefaults.standard.set(encode(([record] + load()).prefix(limit).map { $0 }), forKey: key)
        RideProgressStore.sync(vehicleId: RideProgressStore.activeVehicleId)
    }

    private static let checkpointKey = "rideverse.rideLog.checkpoint"
    /// Zwischenstand der laufenden Fahrt; bleibt wie die Fahrten auf dem Gerät.
    static func saveCheckpoint(_ record: RideRecord) { UserDefaults.standard.set(encode([record]), forKey: checkpointKey) }
    static func clearCheckpoint() { UserDefaults.standard.removeObject(forKey: checkpointKey) }
    static func recoverCheckpoint() {
        guard let text = UserDefaults.standard.string(forKey: checkpointKey) else { return }
        clearCheckpoint()
        guard let record = decode(text).first, !load().contains(where: { abs($0.startedAt.timeIntervalSince(record.startedAt)) < 1 }) else { return }
        add(record)
    }

    /// Löscht die Fahrten und alles daraus Berechnete (Rekorde, Abzeichen, Serie).
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        clearCheckpoint()
        RideProgressStore.clear()
    }
}
