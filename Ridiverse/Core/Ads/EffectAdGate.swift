import Foundation

/// Video mit Prämie vor jedem Wechsel der Profil-Animation, ohne Ausnahme. Admin-Konten sehen Googles Testanzeigen.
@MainActor
enum EffectAdGate {
    enum Result { case watched, cancelled, unavailable }

    static func isOn(for user: User?) -> Bool {
        guard let user, FeatureSwitch.effectAds else { return false }
        return user.role == .admin || AdConfig.isValid(AdConfig.rewardedEffectID)
    }

    static func needsAd(_ effect: String, active: String, user: User?) -> Bool {
        isOn(for: user) && EffectAdPolicy.needsAd(effect, active: active)
    }

    /// Zeigt das Video. `unavailable`: Google hatte keine Anzeige.
    static func watch(user: User, unitID: String = AdConfig.rewardedEffectID, customData: String? = nil) async -> Result {
        let isAdmin = user.role == .admin
        guard await AdService.shared.prepare(for: user, allowPlus: true) else { return .unavailable }
        let unit = isAdmin ? AdConfig.rewardedTestID : unitID
        switch await RewardedAdPresenter().present(unitID: unit, userID: user.uid, customData: customData) {
        case .rewarded: return .watched
        case .cancelled: return .cancelled
        case .unavailable: return .unavailable
        }
    }
}
