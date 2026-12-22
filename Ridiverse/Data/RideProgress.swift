import Foundation

/// Fortschritt über alle Fahrten. `RideLog` behält nur die letzten 50 Fahrten; Rekorde, Serie und Abzeichen sollen aber nicht
/// verschwinden. Deshalb wird jede Fahrt hier einmal aufaddiert. Alles bleibt auf dem Gerät, nichts wird übertragen.
struct RideProgress: Codable, Equatable {
    var totalMeters: Double = 0
    var rideCount: Int = 0
    var topSpeedMps: Double = 0
    var longestMeters: Double = 0
    /// Beste Wochenserie, die je erreicht wurde.
    var bestStreak: Int = 0
    /// Gefahrene Meter je Kalendertag (Schlüssel „jjjj-MM-tt“).
    var dayMeters: [String: Double] = [:]
    /// Gefahrene Meter je Fahrzeug (Garagen-ID): gezählt wird das Fahrzeug, das beim Ende der Fahrt aktiv war.
    var vehicleMeters: [String: Double] = [:]
    var lastStartMillis: Int64 = 0

    /// Wochen beginnen am Montag, unabhängig von den Geräteeinstellungen.
    static var calendar: Calendar { Calendar(identifier: .iso8601) }

    static func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func weekStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    mutating func count(_ ride: RideRecord, vehicleId: String?) {
        totalMeters += ride.distanceMeters
        rideCount += 1
        topSpeedMps = max(topSpeedMps, ride.maxSpeedMps)
        longestMeters = max(longestMeters, ride.distanceMeters)
        dayMeters[Self.dayKey(ride.startedAt), default: 0] += ride.distanceMeters
        if let vehicleId { vehicleMeters[vehicleId, default: 0] += ride.distanceMeters }
        lastStartMillis = max(lastStartMillis, Self.millis(ride))
        bestStreak = max(bestStreak, streakWeeks(now: ride.startedAt))
    }

    static func millis(_ ride: RideRecord) -> Int64 { Int64(ride.startedAt.timeIntervalSince1970 * 1000) }

    func meters(on date: Date) -> Double { dayMeters[Self.dayKey(date)] ?? 0 }

    /// Meter der Kalenderwoche (Montag bis Sonntag), in der `date` liegt.
    func weekMeters(containing date: Date) -> Double {
        let start = Self.weekStart(date)
        return (0..<7).reduce(0) { sum, offset in
            guard let day = Self.calendar.date(byAdding: .day, value: offset, to: start) else { return sum }
            return sum + meters(on: day)
        }
    }

    /// Aufeinanderfolgende Wochen mit mindestens einer Fahrt. Bewusst Wochen statt Tage: Bei schlechtem Wetter soll niemand fahren müssen.
    /// Ist in der laufenden Woche noch nichts gefahren, bleibt die Serie bis Sonntag bestehen.
    func streakWeeks(now: Date) -> Int {
        var week = now
        if weekMeters(containing: week) <= 0 { week = Self.previousWeek(week) }
        var streak = 0
        while weekMeters(containing: week) > 0 {
            streak += 1
            week = Self.previousWeek(week)
        }
        return streak
    }

    private static func previousWeek(_ date: Date) -> Date {
        calendar.date(byAdding: .day, value: -7, to: date) ?? date.addingTimeInterval(-7 * 24 * 60 * 60)
    }
}

/// Speichert den Fortschritt auf dem Gerät und das gewählte Wochenziel.
enum RideProgressStore {
    private static let key = "rideverse.rideProgress"
    private static let activeKey = "rideverse.garage.activeVehicle"
    static let goalKey = "rideverse.rideGoalKm"
    static let defaultGoalKm = 25
    static let goalChoices = [10, 25, 50, 100, 200]

    /// Aktives Fahrzeug der Garage; schreibt die Garage bei jeder Änderung mit.
    static var activeVehicleId: String? {
        get { UserDefaults.standard.string(forKey: activeKey) }
        set { UserDefaults.standard.set(newValue, forKey: activeKey) }
    }

    /// Gespeicherter Stand, ohne das Fahrtenbuch zu lesen (schnell, auch beim Zeichnen).
    static func current() -> RideProgress {
        guard let data = UserDefaults.standard.data(forKey: key), let value = try? JSONDecoder().decode(RideProgress.self, from: data) else { return RideProgress() }
        return value
    }

    /// Zählt Fahrten aus dem Fahrtenbuch, die noch nicht im Fortschritt stehen, und gibt den neuen Stand zurück.
    @discardableResult
    static func sync(vehicleId: String? = nil) -> RideProgress {
        var progress = current()
        let fresh = RideLog.load().filter { RideProgress.millis($0) > progress.lastStartMillis }.sorted { $0.startedAt < $1.startedAt }
        guard !fresh.isEmpty else { return progress }
        for ride in fresh { progress.count(ride, vehicleId: vehicleId) }
        if let data = try? JSONEncoder().encode(progress) { UserDefaults.standard.set(data, forKey: key) }
        return progress
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// Abzeichen für Strecke, Anzahl und Regelmäßigkeit. Absichtlich keines für Geschwindigkeit – die App belohnt kein Rasen.
struct RideBadge: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let detail: String
    /// 0…1; ab 1 erreicht.
    let fraction: Double
    var isEarned: Bool { fraction >= 1 }

    static func all(for progress: RideProgress) -> [RideBadge] {
        let km = progress.totalMeters / 1000
        var badges = [RideBadge(id: "first", icon: "flag.checkered", title: featureText("Erste Fahrt", "First ride"),
                                detail: featureText("Eine Fahrt aufzeichnen", "Record one ride"), fraction: min(1, Double(progress.rideCount)))]
        for goal in [50, 100, 250, 500, 1000, 2500] {
            badges.append(RideBadge(id: "km\(goal)", icon: "road.lanes", title: "\(goal) km",
                                    detail: featureText("\(goal) km insgesamt", "\(goal) km in total"), fraction: min(1, km / Double(goal))))
        }
        for goal in [10, 50] {
            badges.append(RideBadge(id: "rides\(goal)", icon: "repeat", title: featureText("\(goal) Fahrten", "\(goal) rides"),
                                    detail: featureText("\(goal) Fahrten aufzeichnen", "Record \(goal) rides"), fraction: min(1, Double(progress.rideCount) / Double(goal))))
        }
        for goal in [4, 12] {
            badges.append(RideBadge(id: "weeks\(goal)", icon: "flame.fill", title: featureText("\(goal) Wochen", "\(goal) weeks"),
                                    detail: featureText("\(goal) Wochen in Folge gefahren", "Rode \(goal) weeks in a row"), fraction: min(1, Double(progress.bestStreak) / Double(goal))))
        }
        badges.append(RideBadge(id: "tour20", icon: "map.fill", title: featureText("Tour", "Tour"),
                                detail: featureText("20 km in einer Fahrt", "20 km in one ride"), fraction: min(1, progress.longestMeters / 20_000)))
        return badges
    }
}
