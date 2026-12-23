import Foundation

/// Plattformneutrales Format für „Handy wechseln“ (Gegenstück: Android `TransferMapping.kt`). Übersetzt zwischen UserDefaults und
/// dem gemeinsamen JSON. Niemals dabei: Anmeldung, Geräte- und Push-Kennungen, Schlüssel, Berechtigungen und eingeschaltete
/// Standortfreigaben.
enum TransferMapping {
    static let format = "rideverse.transfer"
    static let version = 2
    /// Fahrtstrecken werden für die Übertragung auf höchstens so viele Punkte ausgedünnt.
    private static let routePoints = 300

    private static var defaults: UserDefaults { .standard }
    private static let rideLogKey = "rideverse.rideLog"
    private static let progressKey = "rideverse.rideProgress"
    private static let carePrefix = "rideverse.carePlan."
    private static let maintenancePrefix = "rideverse.maintenance."
    private static let reminderPrefix = "rideverse.maintenanceReminder."

    /// Einfache Werte, bei denen sich nur der Schlüssel unterscheidet: gemeinsamer Name → UserDefaults.
    private static let flags = [
        "openReminder": "rideverse.reminder.open.enabled", "feedShowsImages": "feedShowsImages", "feedAutoAdvance": "feedAutoAdvance",
        "cameraGrid": "rideverse.camera.grid", "photoSoundMuted": "rideverse.photoSoundMuted", "countRides": "rideverse.level.countRides",
    ]
    private static let texts = [
        "activeVehicle": "rideverse.garage.activeVehicle", "fuel": "rideverse.fuel", "tempoSticker": "rideverse.tempoSticker",
        "homeCity": "clubs.homeCity", "sosTone": "sos-system-tone", "zweitaktCenter": "zweitakt.center.v1",
    ]
    private static let numbers = ["goalKm": "rideverse.rideGoalKm", "zweitaktRadiusKm": "zweitakt.radius.v1"]
    private static func lists(_ uid: String) -> [(name: String, key: String, limit: Int)] {
        [("zweitaktFavorites", "zweitakt.favorites.v1", 200), ("zweitaktReminders", "zweitakt.reminders.v1", 200),
         ("soundFavorites", "rideverse.sounds.favorites", 500), ("soundHistory", "rideverse.sounds.history", 20),
         ("searchHistory", "rideverse.searchHistory", 20), ("hiddenPosts", "hidden_\(uid)", 500)]
    }

    // MARK: Export

    static func export(uid: String) throws -> String {
        var root: [String: Any] = ["format": format, "version": version, "source": "ios", "createdAt": millis(Date())]

        let rides = RideLog.load()
        if !rides.isEmpty {
            root["rides"] = rides.map { ride -> [String: Any] in
                var row: [String: Any] = ["start": millis(ride.startedAt), "duration": ride.durationSeconds,
                                          "distance": ride.distanceMeters, "maxSpeed": ride.maxSpeedMps]
                if !ride.route.isEmpty { row["route"] = thinned(ride.route) }
                return row
            }
        }
        // Noch nicht gezählte Fahrten erst in den Fortschritt übernehmen.
        let progress = RideProgressStore.sync(vehicleId: RideProgressStore.activeVehicleId)
        if progress.rideCount > 0 {
            root["progress"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(progress))
        }
        let care = careExport()
        if !care.isEmpty { root["care"] = care }

        var ride: [String: Any] = [:]
        let prefix = "local-rides-\(uid)-"
        if let auto = defaults.object(forKey: prefix + "auto") as? Bool { ride["auto"] = auto }
        if let count = defaults.object(forKey: prefix + "count") as? Int { ride["count"] = count }
        if let average = defaults.object(forKey: prefix + "average") as? Double { ride["average"] = average }
        if !ride.isEmpty { root["rideSettings"] = ride }

        let zone = "liveshare-\(uid)-"
        if let lat = defaults.object(forKey: zone + "lat") as? Double, let lon = defaults.object(forKey: zone + "lon") as? Double {
            root["privacyZone"] = ["lat": lat, "lon": lon, "radius": defaults.object(forKey: zone + "radius") as? Double ?? 500]
        }
        if let value = defaults.string(forKey: AppearanceSetting.storageKey) { root["appearance"] = value }
        if let value = defaults.string(forKey: RVPalette.storageKey) { root["palette"] = value }
        if let value = defaults.object(forKey: RVPalette.customKey) as? Int { root["customColor"] = value }
        if let value = defaults.string(forKey: AppLanguage.storageKey) { root["language"] = value }
        var switches: [String: Any] = [:]
        if let value = defaults.object(forKey: AppSwitches.sosKey) as? Bool { switches["sos"] = value }
        if let value = defaults.object(forKey: AppSwitches.locationKey) as? Bool { switches["location"] = value }
        if !switches.isEmpty { root["switches"] = switches }

        for (name, key) in flags { if let value = defaults.object(forKey: key) as? Bool { root[name] = value } }
        for (name, key) in texts { if let value = defaults.string(forKey: key) { root[name] = value } }
        for (name, key) in numbers { if let value = defaults.object(forKey: key) as? Int { root[name] = value } }
        for list in lists(uid) {
            if let value = defaults.stringArray(forKey: list.key), !value.isEmpty { root[list.name] = value }
        }
        if let data = defaults.data(forKey: "repair-history-" + uid), let value = try? JSONSerialization.jsonObject(with: data) {
            root["repairHistory"] = value
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private static func careExport() -> [String: Any] {
        var vehicles = Set<String>()
        for key in defaults.dictionaryRepresentation().keys {
            for prefix in [carePrefix, maintenancePrefix] where key.hasPrefix(prefix) { vehicles.insert(String(key.dropFirst(prefix.count))) }
        }
        var care: [String: Any] = [:]
        for vehicle in vehicles {
            var row: [String: Any] = [:]
            if defaults.data(forKey: carePrefix + vehicle) != nil {
                let plan = CarePlanStore.plan(vehicle)
                row["level"] = plan.level.rawValue
                row["goals"] = plan.goals.map { $0.rawValue }
            }
            let entries = MaintenanceStore.entries(vehicle)
            if !entries.isEmpty {
                row["entries"] = entries.mapValues { entry -> [String: Any] in ["doneAt": millis(entry.doneAt), "meters": entry.meters] }
            }
            if MaintenanceStore.remindersOn(vehicle) { row["reminders"] = true }
            if !row.isEmpty { care[vehicle] = row }
        }
        return care
    }

    // MARK: Import

    enum Failure: LocalizedError {
        case unreadable, newer, empty
        var errorDescription: String? {
            switch self {
            case .unreadable: return featureText("Die Daten konnten nicht gelesen werden.", "The data could not be read.")
            case .newer: return featureText("Das alte Handy hat eine neuere App. Aktualisiere RideVerse auf diesem Handy.", "The old phone has a newer app. Update RideVerse on this phone.")
            case .empty: return featureText("Keine passenden Daten. Aktualisiere RideVerse auf beiden Handys.", "No matching data. Update RideVerse on both phones.")
            }
        }
    }

    /// Übernimmt das Paket. Darstellung und Sprache bauen die Oberfläche neu auf und kommen deshalb erst mit dem Rückgabewert.
    static func apply(_ payload: String, uid: String) throws -> () -> Void {
        guard let root = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] else { throw Failure.unreadable }
        guard root["format"] as? String == format else {
            try applyOld(root, uid: uid)
            return {}
        }
        guard (root["version"] as? Int ?? 0) <= version else { throw Failure.newer }
        // Nur Kopfdaten: auf dem alten Handy gab es nichts zu übertragen.
        guard root.keys.contains(where: { !["format", "version", "source", "createdAt"].contains($0) }) else { throw Failure.empty }

        if let rows = root["rides"] as? [[String: Any]] { applyRides(rows) }
        if let raw = root["progress"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: raw),
           let progress = try? JSONDecoder().decode(RideProgress.self, from: data) {
            // Der weiter fortgeschrittene Stand gewinnt als Ganzes; Summieren würde Fahrten doppelt zählen.
            if progress.totalMeters >= RideProgressStore.current().totalMeters, let encoded = try? JSONEncoder().encode(progress) {
                defaults.set(encoded, forKey: progressKey)
            }
        }
        if let care = root["care"] as? [String: [String: Any]] { applyCare(care) }
        if let ride = root["rideSettings"] as? [String: Any] {
            let prefix = "local-rides-\(uid)-"
            if let auto = ride["auto"] as? Bool { defaults.set(auto, forKey: prefix + "auto") }
            if let count = ride["count"] as? Int { defaults.set(count, forKey: prefix + "count") }
            if let average = (ride["average"] as? NSNumber)?.doubleValue { defaults.set(average, forKey: prefix + "average") }
        }
        if let area = root["privacyZone"] as? [String: Any], let lat = (area["lat"] as? NSNumber)?.doubleValue, let lon = (area["lon"] as? NSNumber)?.doubleValue {
            let zone = "liveshare-\(uid)-"
            defaults.set(lat, forKey: zone + "lat")
            defaults.set(lon, forKey: zone + "lon")
            defaults.set(min(2000, max(100, (area["radius"] as? NSNumber)?.doubleValue ?? 500)), forKey: zone + "radius")
        }
        if let switches = root["switches"] as? [String: Any] {
            if let value = switches["sos"] as? Bool { defaults.set(value, forKey: AppSwitches.sosKey) }
            if let value = switches["location"] as? Bool { defaults.set(value, forKey: AppSwitches.locationKey) }
        }
        for (name, key) in flags { if let value = root[name] as? Bool { defaults.set(value, forKey: key) } }
        for (name, key) in texts { if let value = root[name] as? String { defaults.set(value, forKey: key) } }
        for (name, key) in numbers { if let value = root[name] as? Int, value > 0 { defaults.set(value, forKey: key) } }
        for list in lists(uid) {
            guard let imported = root[list.name] as? [String] else { continue }
            var seen = Set<String>()
            let merged = (imported + (defaults.stringArray(forKey: list.key) ?? [])).filter { seen.insert($0).inserted }
            defaults.set(Array(merged.prefix(list.limit)), forKey: list.key)
        }
        if let history = root["repairHistory"] as? [[String: Any]], let data = try? JSONSerialization.data(withJSONObject: history) {
            defaults.set(data, forKey: "repair-history-" + uid)
        }
        return { applyLook(root) }
    }

    private static func applyRides(_ rows: [[String: Any]]) {
        let imported = rows.compactMap { row -> RideRecord? in
            guard let start = (row["start"] as? NSNumber)?.int64Value, let duration = (row["duration"] as? NSNumber)?.doubleValue,
                  let distance = (row["distance"] as? NSNumber)?.doubleValue, let speed = (row["maxSpeed"] as? NSNumber)?.doubleValue else { return nil }
            let route = (row["route"] as? [[Double]] ?? []).filter { $0.count == 2 }
            return RideRecord(startedAt: Date(timeIntervalSince1970: Double(start) / 1000), durationSeconds: duration,
                              distanceMeters: distance, maxSpeedMps: speed, route: route)
        }
        // Gleiche Startzeit = gleiche Fahrt; die Fassung mit Strecke bleibt.
        var byStart: [Int64: RideRecord] = [:]
        for ride in RideLog.load() + imported {
            let start = RideProgress.millis(ride)
            if byStart[start] == nil || !ride.route.isEmpty { byStart[start] = ride }
        }
        let merged = byStart.values.sorted { $0.startedAt > $1.startedAt }
        defaults.set(RideLog.encode(merged), forKey: rideLogKey)
    }

    private static func applyCare(_ care: [String: [String: Any]]) {
        for (vehicle, row) in care {
            if let level = row["level"] as? String {
                let goals = (row["goals"] as? [String] ?? []).compactMap { CareGoal(rawValue: $0) }
                CarePlanStore.save(CarePlan(level: CareLevel(rawValue: level) ?? .standard, goals: goals), vehicleId: vehicle)
            }
            if let raw = row["entries"] as? [String: [String: Any]] {
                var entries = MaintenanceStore.entries(vehicle)
                for (task, value) in raw {
                    guard let doneAt = (value["doneAt"] as? NSNumber)?.int64Value else { continue }
                    entries[task] = MaintenanceEntry(doneAt: Date(timeIntervalSince1970: Double(doneAt) / 1000),
                                                     meters: (value["meters"] as? NSNumber)?.doubleValue ?? 0)
                }
                MaintenanceStore.save(entries, vehicleId: vehicle)
            }
            if row["reminders"] as? Bool == true { defaults.set(true, forKey: reminderPrefix + vehicle) }
        }
    }

    private static func applyLook(_ root: [String: Any]) {
        if let value = root["customColor"] as? Int {
            defaults.set(value, forKey: RVPalette.customKey)
            defaults.set(defaults.integer(forKey: "rideverse.palette.customTick") + 1, forKey: "rideverse.palette.customTick")
        }
        if let value = root["palette"] as? String, RVPalette(rawValue: value) != nil { defaults.set(value, forKey: RVPalette.storageKey) }
        if let value = root["appearance"] as? String, AppearanceSetting(rawValue: value) != nil { defaults.set(value, forKey: AppearanceSetting.storageKey) }
        if let value = root["language"] as? String, let language = AppLanguage(rawValue: value) { language.apply() }
    }

    /// Pakete älterer iPhone-Versionen: flache UserDefaults-Schlüssel.
    private static func applyOld(_ values: [String: Any], uid: String) throws {
        let allowed = Set([rideLogKey, "rideverse.fuel", AppLanguage.storageKey, AppearanceSetting.storageKey, RVPalette.storageKey, RVPalette.customKey]
            + ["lat", "lon", "radius"].map { "liveshare-\(uid)-\($0)" }
            + ["auto", "count", "average"].map { "local-rides-\(uid)-\($0)" })
        let matching = values.filter { allowed.contains($0.key) }
        guard !matching.isEmpty else { throw Failure.empty }
        for (key, value) in matching { defaults.set(value, forKey: key) }
    }

    // MARK: Hilfen

    private static func millis(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    private static func thinned(_ route: [[Double]]) -> [[Double]] {
        guard route.count > routePoints else { return route }
        let step = Double(route.count - 1) / Double(routePoints - 1)
        return (0..<routePoints).map { route[min(route.count - 1, Int((Double($0) * step).rounded()))] }
    }
}
