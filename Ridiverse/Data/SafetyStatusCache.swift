import Foundation
import FirebaseAuth

/// Lokaler Zwischenspeicher der SOS-Einstellungen (Ergebnis der Cloud Function `getSafetyStatus`).
///
/// Grund: `getSafetyStatus` ist ein Callable und hat – anders als direkte Firestore-Lesezugriffe – keinen
/// eingebauten Offline-Cache. Ohne diesen Speicher ist die Fahrt-/SOS-Oberfläche beim Start leer und der
/// SOS-Knopf reagiert offline nicht, bis der Server geantwortet hat. Hier merken wir uns pro Nutzer den
/// zuletzt bekannten Stand und zeigen ihn sofort an; sobald Netz da ist, überschreibt `refreshNow` ihn.
///
/// Bewusst NUR die stabilen Einstellungen. Flüchtige Felder eines laufenden Alarms (`volatileKeys`) werden
/// nicht gespeichert, damit kein alter Alarm aus dem Cache „wiederaufersteht“. Entspricht der Android-Seite
/// (`SafetyStatusCache`). Hier liegt nichts Geheimes – dieselben Daten zeigt der eigene Account.
enum SafetyStatusCache {
    private static let volatileKeys: Set<String> = ["incident", "serverNow"]

    private static func storageKey(_ uid: String) -> String { "rideverse_safety_cache_\(uid)" }
    private static var uid: String? { Auth.auth().currentUser?.uid }

    /// Zuletzt gespeicherter Stand des Nutzers, oder nil (noch nie online gewesen / anderer Nutzer).
    static func load() -> [String: Any]? {
        guard let uid = uid,
              let data = UserDefaults.standard.data(forKey: storageKey(uid)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object
    }

    /// Stabile Einstellungen nach einem erfolgreichen `getSafetyStatus` sichern.
    static func save(_ status: [String: Any]) {
        guard let uid = uid else { return }
        let stable = status.filter { !volatileKeys.contains($0.key) }
        guard JSONSerialization.isValidJSONObject(stable),
              let data = try? JSONSerialization.data(withJSONObject: stable)
        else { return }
        UserDefaults.standard.set(data, forKey: storageKey(uid))
    }

    /// Beim Abmelden/Kontowechsel entfernen, damit kein fremder Stand angezeigt wird.
    static func clear() {
        guard let uid = uid else { return }
        UserDefaults.standard.removeObject(forKey: storageKey(uid))
    }
}
