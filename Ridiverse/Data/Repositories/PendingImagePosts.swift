import FirebaseFirestore
import Foundation

/// Merkt sich Bildbeiträge, deren Bilder noch hochgeladen werden. Das Dokument muss vor den Bildern angelegt sein (die
/// Speicherregel prüft darüber den Besitzer); wird die App dazwischen beendet, bliebe sonst ein leerer Beitrag stehen.
@MainActor enum PendingImagePosts {
    /// In diesem Start der App begonnen: läuft noch und darf nicht aufgeräumt werden.
    private static var active: Set<String> = []
    private static var cleaning = false

    private static func key(_ uid: String) -> String { "rideverse.pendingImagePosts." + uid }
    private static func list(_ uid: String) -> [String] { UserDefaults.standard.stringArray(forKey: key(uid)) ?? [] }

    static func begin(_ id: String, uid: String) {
        active.insert(id)
        UserDefaults.standard.set(list(uid) + [id], forKey: key(uid))
    }

    static func finish(_ id: String, uid: String) {
        active.remove(id)
        forget(id, uid: uid)
    }

    /// Hochladen gescheitert und Löschen nicht bestätigt: Der Merker bleibt für den nächsten Versuch.
    static func keepForCleanup(_ id: String) { active.remove(id) }

    private static func forget(_ id: String, uid: String) {
        let rest = list(uid).filter { $0 != id }
        if rest.isEmpty { UserDefaults.standard.removeObject(forKey: key(uid)) } else { UserDefaults.standard.set(rest, forKey: key(uid)) }
    }

    /// Nach dem Start: eigene Beiträge ohne Bild entfernen. Text und Bild liegen weiter als Entwurf unter „+“.
    static func cleanUp(uid: String) async {
        guard !cleaning else { return }
        cleaning = true
        defer { cleaning = false }
        for id in list(uid) where !active.contains(id) {
            let document = Firestore.firestore().collection("posts").document(id)
            do {
                let snapshot = try await document.getDocument(source: .server)
                let image = snapshot.data()?["imageUrl"] as? String ?? ""
                if snapshot.exists && image.isEmpty && snapshot.data()?["authorUid"] as? String == uid { try await document.delete() }
                forget(id, uid: uid)
            } catch { continue }
        }
    }
}
