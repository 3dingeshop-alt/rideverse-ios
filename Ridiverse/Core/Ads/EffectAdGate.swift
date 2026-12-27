import Foundation
import FirebaseRemoteConfig

/// Video mit Prämie vor dem Wechsel der Profil-Animation. Für Nutzer aus, bis Remote Config `effect_ads_enabled` auf true steht;
/// Admin-Konten sehen immer Googles Testanzeigen.
@MainActor
enum EffectAdGate {
    enum Result { case watched, cancelled, unavailable }

    static func isOn(for user: User?) -> Bool {
        guard let user, FeatureSwitch.effectAds else { return false }
        if user.role == .admin { return true }
        guard AdConfig.isValid(AdConfig.rewardedEffectID), RemoteConfig.remoteConfig()["effect_ads_enabled"].boolValue else { return false }
        return FeedAdPolicy.isEligible(isPlus: user.isPlus, isChildOrUnknown: AdService.ageFlags(for: user).1)
    }

    static func needsAd(_ effect: String, active: String, user: User?) -> Bool {
        isOn(for: user) && EffectAdPolicy.needsAd(effect, active: active)
    }

    /// Zeigt das Video. `unavailable`: Google hatte keine Anzeige.
    static func watch(user: User, unitID: String = AdConfig.rewardedEffectID) async -> Result {
        let isAdmin = user.role == .admin
        guard await AdService.shared.prepare(for: user, allowPlus: isAdmin) else { return .unavailable }
        let unit = isAdmin ? AdConfig.rewardedTestID : unitID
        switch await RewardedAdPresenter().present(unitID: unit, userID: user.uid, customData: nil) {
        case .rewarded: return .watched
        case .cancelled: return .cancelled
        case .unavailable: return .unavailable
        }
    }
}
