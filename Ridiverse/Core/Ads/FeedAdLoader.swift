import UIKit
import GoogleMobileAds

/// Lädt genau eine native Anzeige für den Videofeed (stumm, nicht personalisiert). Google meldet sich auf dem Haupt-Thread.
final class FeedAdLoader: NSObject, GADNativeAdLoaderDelegate {
    private var loader: GADAdLoader?
    private var completion: ((GADNativeAd?) -> Void)?

    @MainActor
    func load(unitID: String, completion: @escaping (GADNativeAd?) -> Void) {
        let video = GADVideoOptions()
        video.startMuted = true
        let media = GADNativeAdMediaAdLoaderOptions()
        media.mediaAspectRatio = .any
        let choices = GADNativeAdViewAdOptions()
        choices.preferredAdChoicesPosition = .topRightCorner

        self.completion = completion
        let loader = GADAdLoader(adUnitID: unitID, rootViewController: AdService.topViewController(),
                                 adTypes: [.native], options: [video, media, choices])
        loader.delegate = self
        self.loader = loader
        loader.load(AdService.shared.makeRequest())
    }

    func adLoader(_ adLoader: GADAdLoader, didReceive nativeAd: GADNativeAd) { finish(nativeAd) }
    func adLoader(_ adLoader: GADAdLoader, didFailToReceiveAdWithError error: Error) { finish(nil) }

    private func finish(_ ad: GADNativeAd?) {
        completion?(ad)
        completion = nil
        loader = nil
    }
}
