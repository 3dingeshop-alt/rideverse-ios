import Foundation
import FirebaseRemoteConfig

/// Video mit Prämie für besondere Profil-Animationen. Für Nutzer aus, bis Remote Config `effect_ads_enabled` auf true steht;
/// Admin-Konten sehen immer Googles Testanzeigen.
@MainActor
enum EffectAdGate {
    enum Result { case unlocked, cancelled, unavailable }

    static func isOn(for user: User?) -> Bool {
        guard let user, FeatureSwitch.effectAds else { return false }
        if user.role == .admin { return true }
        guard AdConfig.isValid(AdConfig.rewardedEffectID), RemoteConfig.remoteConfig()["effect_ads_enabled"].boolValue else { return false }
        return FeedAdPolicy.isEligible(isPlus: user.isPlus, isChildOrUnknown: AdService.ageFlags(for: user).1)
    }

    static func needsAd(_ effect: String, active: String, user: User?) -> Bool {
        guard let user, isOn(for: user) else { return false }
        return EffectAdPolicy.needsAd(effect, active: active, unlockedUntil: unlocks(user.uid)[effect], now: Date())
    }

    /// Zeigt das Video und merkt sich die Freischaltung. `unavailable`: Google hatte keine Anzeige.
    static func watch(for effect: String, user: User) async -> Result {
        let isAdmin = user.role == .admin
        guard await AdService.shared.prepare(for: user, allowPlus: isAdmin) else { return .unavailable }
        let unit = isAdmin ? AdConfig.rewardedTestID : AdConfig.rewardedEffectID
        switch await RewardedAdPresenter().present(unitID: unit, userID: user.uid, customData: nil) {
        case .rewarded:
            var all = unlocks(user.uid)
            all[effect] = EffectAdPolicy.unlockEnd(from: Date())
            UserDefaults.standard.set(all, forKey: key(user.uid))
            return .unlocked
        case .cancelled: return .cancelled
        case .unavailable: return .unavailable
        }
    }

    private static func key(_ uid: String) -> String { "effect_ad_unlocks_" + uid }
    private static func unlocks(_ uid: String) -> [String: Date] {
        UserDefaults.standard.dictionary(forKey: key(uid)) as? [String: Date] ?? [:]
    }
}
