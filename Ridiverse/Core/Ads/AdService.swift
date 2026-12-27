import UIKit
import GoogleMobileAds
import UserMessagingPlatform

/// Anzeigen-IDs kommen aus der Info.plist (Build-Einstellungen in project.yml). Ohne gültige ID bleibt die jeweilige Werbung aus.
enum AdConfig {
    private static func value(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    /// Gültiges Format eines Anzeigenblocks: ca-app-pub-<16 Ziffern>/<10 Ziffern>.
    static func isValid(_ id: String) -> Bool {
        id.range(of: "^ca-app-pub-[0-9]{16}/[0-9]{10}$", options: .regularExpression) != nil
    }
    static var rewardedUploadID: String { value("RVAdRewardedUploadID") }
    static var rewardedFeedID: String { value("RVAdRewardedFeedID") }
    static var rewardedAdventID: String { value("RVAdRewardedAdventID") }
    /// Native Anzeige im Videofeed.
    static var nativeFeedID: String { value("RVAdNativeFeedID") }
    /// Googles öffentlicher Testblock für native Anzeigen – bringt kein Geld und darf angetippt werden.
    static let nativeTestID = "ca-app-pub-3940256099942544/3986624511"
    /// Video mit Prämie vor dem Wechsel der Profil-Animation, dazu Googles öffentlicher Testblock.
    static var rewardedEffectID: String { value("RVAdRewardedEffectID") }
    /// Kleine Anzeige in Listen (Termine, Clubs, Garage) und freiwilliges Video für „24 Stunden ohne Werbung“.
    static var nativeListID: String { value("RVAdNativeListID") }
    static var rewardedAdFreeID: String { value("RVAdRewardedAdFreeID") }
    static let rewardedTestID = "ca-app-pub-3940256099942544/1712485313"
    static var nativeFeedEnabled: Bool { isValid(nativeFeedID) && FeatureSwitch.feedAds }
    static var uploadAdsEnabled: Bool { isValid(rewardedUploadID) && FeatureSwitch.ads }
    static var feedAdsEnabled: Bool { isValid(rewardedFeedID) && FeatureSwitch.ads }
    static var adventAdsEnabled: Bool { isValid(rewardedAdventID) && FeatureSwitch.ads }
}

/// Einwilligung (UMP), SDK-Start und Anfrage-Einstellungen – gleiches Verhalten wie Android (nicht personalisiert, jugendgerecht).
@MainActor
final class AdService {
    static let shared = AdService()
    private var started = false
    private var preparing = false

    /// Klärt die Einwilligung und startet das SDK. Liefert true, wenn Anzeigen angefragt werden dürfen. Plus-Nutzer sehen nie Werbung.
    /// `allowPlus`: für den Adventskalender (dort ist die Werbung die Erlaubnis zur Teilnahme) und für Testanzeigen der Admins.
    func prepare(for user: User, allowPlus: Bool = false) async -> Bool {
        guard allowPlus || !user.isPlus, AdConfig.uploadAdsEnabled || AdConfig.feedAdsEnabled || AdConfig.adventAdsEnabled || AdConfig.nativeFeedEnabled else { return false }
        if UMPConsentInformation.sharedInstance.canRequestAds { startIfNeeded(for: user); return true }
        guard !preparing else { return false }
        preparing = true
        defer { preparing = false }

        let (underAge, _) = Self.ageFlags(for: user)
        let parameters = UMPRequestParameters()
        parameters.tagForUnderAgeOfConsent = underAge
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UMPConsentInformation.sharedInstance.requestConsentInfoUpdate(with: parameters) { error in
                if error != nil { continuation.resume(); return }
                Task { @MainActor in
                    UMPConsentForm.loadAndPresentIfRequired(from: Self.topViewController()) { _ in continuation.resume() }
                }
            }
        }
        guard UMPConsentInformation.sharedInstance.canRequestAds else { return false }
        startIfNeeded(for: user)
        return true
    }

    /// Muss die App einen Weg anbieten, die Einwilligung zu ändern? Wer noch nie danach gefragt wurde, löst hier keine Abfrage bei Google aus.
    func privacyOptionsRequired(for user: User) async -> Bool {
        let info = UMPConsentInformation.sharedInstance
        guard AdConfig.nativeFeedEnabled, info.consentStatus != .unknown else { return false }
        let parameters = UMPRequestParameters()
        parameters.tagForUnderAgeOfConsent = Self.ageFlags(for: user).0
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            info.requestConsentInfoUpdate(with: parameters) { _ in continuation.resume() }
        }
        return info.privacyOptionsRequirementStatus == .required
    }

    func showPrivacyOptions() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UMPConsentForm.presentPrivacyOptionsForm(from: Self.topViewController()) { _ in continuation.resume() }
        }
    }

    private func startIfNeeded(for user: User) {
        let (underAge, childDirected) = Self.ageFlags(for: user)
        let configuration = GADMobileAds.sharedInstance().requestConfiguration
        configuration.maxAdContentRating = .parentalGuidance
        // Eigenschaften (Google Mobile Ads 11.x). Zuweisung mit Literalen, damit es für Bool und NSNumber gleich kompiliert.
        if underAge { configuration.tagForUnderAgeOfConsent = true } else { configuration.tagForUnderAgeOfConsent = false }
        if childDirected { configuration.tagForChildDirectedTreatment = true } else { configuration.tagForChildDirectedTreatment = false }
        guard !started else { return }
        started = true
        // Der Ton gehört dem Feed: Anzeigen dürfen die Audio-Einstellungen der App nicht umstellen.
        GADMobileAds.sharedInstance().audioVideoManager.audioSessionIsApplicationManaged = true
        GADMobileAds.sharedInstance().start(completionHandler: nil)
    }

    /// (unter Einwilligungsalter, kindgerichtet) – bei unbekanntem Alter vorsichtig wie Android.
    static func ageFlags(for user: User) -> (Bool, Bool) {
        var age: Int?
        if user.birthDateEpochDay > 0 {
            let birth = Date(timeIntervalSince1970: TimeInterval(user.birthDateEpochDay) * 86_400)
            age = Calendar(identifier: .gregorian).dateComponents([.year], from: birth, to: Date()).year
        }
        let under = age == nil || (age ?? 0) < 18 || user.ageMode != .pro
        let child = age == nil || (age ?? 0) < 13 || user.ageMode == .kids
        return (under, child)
    }

    /// Alle Formate fragen nicht personalisiert an.
    func makeRequest() -> GADRequest {
        let request = GADRequest()
        let extras = GADExtras()
        extras.additionalParameters = ["npa": "1"]
        request.register(extras)
        return request
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// Zeigt genau eine Anzeige mit Prämie. Bestätigung für den Server: Firebase-UID als User-ID und Einmal-Nonce als Zusatzdaten (SSV).
final class RewardedAdPresenter: NSObject, GADFullScreenContentDelegate {
    enum Outcome { case rewarded, cancelled, unavailable }

    private var ad: GADRewardedAd?
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var earned = false

    @MainActor
    func present(unitID: String, userID: String, customData: String?) async -> Outcome {
        guard AdConfig.isValid(unitID) else { return .unavailable }
        let loaded: GADRewardedAd? = await withCheckedContinuation { continuation in
            GADRewardedAd.load(withAdUnitID: unitID, request: AdService.shared.makeRequest()) { ad, _ in
                continuation.resume(returning: ad)
            }
        }
        guard let loaded, let root = AdService.topViewController() else { return .unavailable }
        let options = GADServerSideVerificationOptions()
        options.userIdentifier = userID
        if let customData { options.customRewardString = customData }
        loaded.serverSideVerificationOptions = options
        loaded.fullScreenContentDelegate = self
        ad = loaded
        earned = false
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            loaded.present(fromRootViewController: root) { [weak self] in self?.earned = true }
        }
    }

    func adDidDismissFullScreenContent(_ ad: GADFullScreenPresentingAd) { finish(earned ? .rewarded : .cancelled) }
    func ad(_ ad: GADFullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) { finish(.unavailable) }

    private func finish(_ outcome: Outcome) {
        continuation?.resume(returning: outcome)
        continuation = nil
        ad = nil
    }
}
