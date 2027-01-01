import FirebaseAuth
import Foundation

/// Vor einer neuen Gruppe kommt dasselbe Video mit Prämie wie bei der Profil-Animation.
/// Es blockiert nie: Ohne Video geht es trotzdem weiter. Admin-Konten sehen Googles Testanzeige.
@MainActor enum GroupAd {
    static func show() async {
        guard let uid = Auth.auth().currentUser?.uid,
              let user = try? await AuthRepository().getUserById(uid: uid) else { return }
        _ = await EffectAdGate.watch(user: user)
    }
}
