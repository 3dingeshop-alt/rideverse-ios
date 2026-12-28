import SwiftUI
import UserNotifications

/// Freiwillige lokale Erinnerung an gemerkte Termine: am Vortag um 18 Uhr, sonst am Termintag um 8 Uhr.
/// Nur auf diesem Gerät, ohne Server.
@MainActor final class ZweitaktReminders: ObservableObject {
    static let shared = ZweitaktReminders()
    private static let key = "zweitakt.reminders.v1"
    private static let prefix = "zweitakt.reminder."

    @Published private(set) var ids: Set<String>

    private init() { ids = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? []) }

    /// Die Glocke reagiert sofort; fehlt die Mitteilungs-Erlaubnis oder ist es schon zu spät, wird sie wieder zurückgenommen.
    /// Der Rückgabetext erklärt das (nil = alles gut).
    func toggle(_ event: ZweitaktEvent) async -> String? {
        if ids.contains(event.id) { remove(event.id); return nil }
        guard let fireDate = Self.fireDate(startDate: event.startDate) else {
            return featureText("Für diesen Termin ist es für eine Erinnerung schon zu spät.", "It is too late to set a reminder for this event.")
        }
        ids.insert(event.id); persist()
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        guard granted else {
            remove(event.id)
            return featureText("Erlaube Mitteilungen für RideVerse in den iPhone-Einstellungen.", "Allow notifications for RideVerse in the iPhone settings.")
        }
        guard ids.contains(event.id) else { return nil } // inzwischen wieder ausgeschaltet
        schedule(event, at: fireDate)
        return nil
    }

    func remove(_ id: String) {
        guard ids.contains(id) else { return }
        ids.remove(id); persist()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.prefix + id])
    }

    /// Nach dem Laden: verschobene Termine neu einplanen. Ist der neue Zeitpunkt schon vorbei, entfällt die alte Mitteilung.
    func sync(_ events: [ZweitaktEvent]) {
        for event in events where ids.contains(event.id) {
            if let fireDate = Self.fireDate(startDate: event.startDate) {
                schedule(event, at: fireDate)
            } else {
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.prefix + event.id])
            }
        }
    }

    private func schedule(_ event: ZweitaktEvent, at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = event.name
        let parts: [String] = [event.detailDateText, event.ort].filter { !$0.isEmpty }
        content.body = parts.joined(separator: " · ")
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.prefix + event.id, content: content, trigger: trigger))
    }

    private func persist() { UserDefaults.standard.set(Array(ids), forKey: Self.key) }

    private static func fireDate(startDate: String, now: Date = Date()) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let day = parser.date(from: String(startDate.prefix(10))) else { return nil }
        let calendar = Calendar.current
        if let before = calendar.date(byAdding: .day, value: -1, to: day),
           let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: before), evening > now { return evening }
        if let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day), morning > now { return morning }
        return nil
    }
}
