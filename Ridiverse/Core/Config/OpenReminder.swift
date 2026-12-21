import Foundation
import UserNotifications

/// Lokale Erinnerung, RideVerse wieder zu öffnen (21.12.2026): alle 2 Tage um 18 Uhr, solange die App nicht geöffnet wurde, höchstens
/// 5-mal in Folge (10 Tage), danach Ruhe. Jedes Öffnen oder Verlassen der App setzt die Erinnerungen neu. Läuft nur auf dem Gerät
/// (kein Server, keine Pushes an andere); nur wenn Mitteilungen erlaubt sind und der Schalter in „Benachrichtigungen“ an ist.
@MainActor enum OpenReminder {
    static let key = "rideverse.reminder.open.enabled"
    private static let prefix = "rideverse.reminder.open."
    private static let rounds = 5
    private static let hour = 18

    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private static var ids: [String] { (1...rounds).map { prefix + "\($0)" } }

    private static var messages: [(title: String, body: String)] {
        [
            (featureText("Schon lange nicht mehr gefahren?", "Haven't ridden in a while?"), featureText("Schau in RideVerse vorbei: neue Videos, Treffen und Fahrer in deiner Nähe.", "Check RideVerse: new videos, meets and riders near you.")),
            (featureText("Neues in der Community", "News from the community"), featureText("Es gibt neue Beiträge und Videos. Öffne RideVerse und schau rein.", "There are new posts and videos. Open RideVerse and take a look.")),
            (featureText("Treffen in deiner Nähe", "Meets near you"), featureText("Im Zweitakt-Tab stehen die nächsten Termine mit Wetter.", "The Two-stroke tab lists the next events with weather.")),
            (featureText("Deine Garage wartet", "Your garage is waiting"), featureText("Tankstellen, Karte und Garage: alles in RideVerse.", "Fuel stations, map and garage: all in RideVerse.")),
            (featureText("Wir vermissen dich", "We miss you"), featureText("Komm wieder vorbei, die Community freut sich.", "Come back, the community is looking forward to it.")),
        ]
    }

    static func cancel() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }

    /// Alte Erinnerungen löschen und neue ab jetzt einplanen (oder gar keine, wenn aus bzw. keine Erlaubnis).
    static func reschedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard enabled else { return }
        Task {
            let settings = await center.notificationSettings()
            guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
            let calendar = Calendar.current
            for (index, id) in ids.enumerated() {
                guard let day = calendar.date(byAdding: .day, value: 2 * (index + 1), to: Date()),
                      let when = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { continue }
                let content = UNMutableNotificationContent()
                let text = messages[index % messages.count]
                content.title = text.title; content.body = text.body; content.sound = .default
                content.threadIdentifier = "open-reminder"
                let trigger = UNCalendarNotificationTrigger(dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }
}
