import FirebaseAuth
import Foundation

/// Vor einer neuen Gruppe kommt ein Werbevideo. Es blockiert nie: Ohne Video geht es trotzdem weiter.
@MainActor enum GroupAd {
    private static let presenter = RewardedAdPresenter()

    static func show() async {
        guard AdConfig.uploadAdsEnabled, let uid = Auth.auth().currentUser?.uid,
              let user = try? await AuthRepository().getUserById(uid: uid), user.role != .admin,
              await AdService.shared.prepare(for: user) else { return }
        _ = await presenter.present(unitID: AdConfig.rewardedUploadID, userID: uid, customData: UUID().uuidString)
    }
}
