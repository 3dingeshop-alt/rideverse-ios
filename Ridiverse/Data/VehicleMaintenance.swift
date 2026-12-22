import Foundation
import UserNotifications

/// Ein Punkt der Pflege-Checkliste mit Richtwert nach Zeit und – falls Fahrten aufgezeichnet werden – nach Strecke.
struct MaintenanceTask: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let days: Int
    var kilometers: Double? = nil
    /// Kurze Anleitung, wird beim Antippen gezeigt.
    var hint: String = ""
}

/// Zuletzt erledigt: Zeitpunkt und Kilometerstand des Fahrzeugs in der App.
struct MaintenanceEntry: Codable, Equatable {
    let doneAt: Date
    let meters: Double
}

/// Stand eines Punkts, fertig berechnet für die Anzeige.
struct MaintenanceStatus: Identifiable, Equatable {
    let task: MaintenanceTask
    let entry: MaintenanceEntry?
    let dueAt: Date?
    /// 0 = gerade erledigt, 1 = fällig.
    let used: Double
    var id: String { task.id }
    var isDue: Bool { entry != nil && used >= 1 }

    init(task: MaintenanceTask, entry: MaintenanceEntry?, vehicleMeters: Double, now: Date = Date()) {
        self.task = task
        self.entry = entry
        guard let entry else { dueAt = nil; used = 0; return }
        let due = task.id == MaintenanceTask.plateId ? Self.nextPlateChange(after: entry.doneAt)
            : entry.doneAt.addingTimeInterval(Double(task.days) * 24 * 60 * 60)
        dueAt = due
        let time = now.timeIntervalSince(entry.doneAt) / max(1, due.timeIntervalSince(entry.doneAt))
        // Wurde das Fahrtenbuch gelöscht, beginnt der Kilometerstand wieder bei null.
        let driven = vehicleMeters >= entry.meters ? vehicleMeters - entry.meters : vehicleMeters
        let distance = task.kilometers.map { driven / 1000 / $0 } ?? 0
        used = max(0, max(time, distance))
    }

    /// Wer ab Februar erledigt, hat schon das Kennzeichen des neuen Jahres: dann ist erst der März des Folgejahres dran.
    static func nextPlateChange(after date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: date), month = calendar.component(.month, from: date)
        return calendar.date(from: DateComponents(year: month >= 2 ? year + 1 : year, month: 3, day: 1)) ?? date
    }
}

/// Pflege-Einträge je Fahrzeug, nur auf dem Gerät.
enum MaintenanceStore {
    private static func key(_ vehicleId: String) -> String { "rideverse.maintenance." + vehicleId }
    private static func reminderKey(_ vehicleId: String) -> String { "rideverse.maintenanceReminder." + vehicleId }
    private static func notificationId(_ vehicleId: String) -> String { "maintenance-" + vehicleId }

    static func entries(_ vehicleId: String) -> [String: MaintenanceEntry] {
        guard let data = UserDefaults.standard.data(forKey: key(vehicleId)) else { return [:] }
        return (try? JSONDecoder().decode([String: MaintenanceEntry].self, from: data)) ?? [:]
    }

    static func save(_ entries: [String: MaintenanceEntry], vehicleId: String) {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key(vehicleId)) }
    }

    static func statuses(for vehicle: ScooterProfile) -> [MaintenanceStatus] {
        let saved = entries(vehicle.id)
        let meters = RideProgressStore.current().vehicleMeters[vehicle.id] ?? 0
        return MaintenanceTask.list(for: vehicle.vehicleCategory, plan: CarePlanStore.plan(vehicle.id)).map { MaintenanceStatus(task: $0, entry: saved[$0.id], vehicleMeters: meters) }
    }

    static func remindersOn(_ vehicleId: String) -> Bool { UserDefaults.standard.bool(forKey: reminderKey(vehicleId)) }

    /// Räumt beim Löschen eines Fahrzeugs auf.
    static func remove(_ vehicleId: String) {
        UserDefaults.standard.removeObject(forKey: key(vehicleId))
        UserDefaults.standard.removeObject(forKey: reminderKey(vehicleId))
        CarePlanStore.remove(vehicleId)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationId(vehicleId)])
    }

    /// Neues Fahrzeug: auf Wunsch gilt heute alles als geprüft, damit Abstände und Erinnerungen sofort laufen.
    static func start(_ setup: CareSetup, for vehicle: ScooterProfile) {
        CarePlanStore.save(setup.plan, vehicleId: vehicle.id)
        guard setup.startFresh else { return }
        let now = MaintenanceEntry(doneAt: Date(), meters: 0)
        // Das Kennzeichen gehört nicht dazu: Ob es das aktuelle ist, weiß nur die Person selbst.
        let checked = MaintenanceTask.list(for: vehicle.vehicleCategory, plan: setup.plan).filter { $0.id != MaintenanceTask.plateId }
        save(Dictionary(uniqueKeysWithValues: checked.map { ($0.id, now) }), vehicleId: vehicle.id)
    }

    /// Schaltet die Erinnerung um. Gibt `false` zurück, wenn Mitteilungen in iOS nicht erlaubt sind.
    static func setReminders(_ on: Bool, for vehicle: ScooterProfile) async -> Bool {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return false }
        }
        UserDefaults.standard.set(on, forKey: reminderKey(vehicle.id))
        reschedule(for: vehicle)
        return true
    }

    /// Höchstens eine geplante Erinnerung je Fahrzeug: der nächste fällige Punkt um 17 Uhr.
    static func reschedule(for vehicle: ScooterProfile) {
        let center = UNUserNotificationCenter.current(), id = notificationId(vehicle.id)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard remindersOn(vehicle.id) else { return }
        let next = statuses(for: vehicle).compactMap { status in status.dueAt.map { (status.task, $0) } }
            .filter { $0.1 > Date() }
            .min { $0.1 < $1.1 }
        guard let next else { return }
        let content = UNMutableNotificationContent()
        content.title = vehicle.displayName
        content.body = featureText("Pflege fällig: ", "Maintenance due: ") + next.0.title
        content.sound = .default
        var when = Calendar.current.dateComponents([.year, .month, .day], from: next.1)
        when.hour = 17
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
}

extension ScooterProfile {
    /// Spitzname, sonst Marke und Modell.
    var displayName: String { nickname.isEmpty ? "\(brand) \(model)" : nickname }
}
