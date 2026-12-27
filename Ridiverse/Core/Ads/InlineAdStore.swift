import SwiftUI
import FirebaseRemoteConfig
import GoogleMobileAds

/// Hält je Platz höchstens eine kleine Anzeige bereit. Admin-Konten sehen immer Googles Testanzeigen.
@MainActor
final class InlineAdStore: ObservableObject {
    static let shared = InlineAdStore()

    private struct Entry {
        let ad: GADNativeAd
        let loadedAt: Date
        let uid: String
    }

    @Published private var entries: [InlineAdPlace: Entry] = [:]
    private var loaders: [InlineAdPlace: FeedAdLoader] = [:]
    private var lastAttempt: [InlineAdPlace: Date] = [:]

    private static let retrySeconds: TimeInterval = 60
    /// Google lässt geladene Anzeigen nach einer Stunde verfallen.
    private static let maxAge: TimeInterval = 55 * 60

    static func isOn(_ place: InlineAdPlace, for user: User) -> Bool {
        guard FeatureSwitch.listAds, !AdFreePass.isActive(user.uid), !RideSafetyMonitor.shared.rideActive else { return false }
        return isOffered(place, for: user)
    }

    /// Bekommt dieses Konto hier überhaupt Werbung (unabhängig von „24 Stunden ohne Werbung“)?
    static func isOffered(_ place: InlineAdPlace, for user: User) -> Bool {
        if user.role == .admin { return true }
        guard AdConfig.isValid(AdConfig.nativeListID), RemoteConfig.remoteConfig()[place.remoteKey].boolValue else { return false }
        return FeedAdPolicy.isEligible(isPlus: user.isPlus, isChildOrUnknown: AdService.ageFlags(for: user).1)
    }

    func ad(_ place: InlineAdPlace, for user: User) -> GADNativeAd? {
        guard Self.isOn(place, for: user), let entry = entries[place], entry.uid == user.uid else { return nil }
        return entry.ad
    }

    func load(_ place: InlineAdPlace, for user: User) {
        guard Self.isOn(place, for: user), loaders[place] == nil, !EnergySaver.shared.warm, !EnergySaver.shared.active else { return }
        if let entry = entries[place], entry.uid == user.uid, Date().timeIntervalSince(entry.loadedAt) < Self.maxAge { return }
        guard Date().timeIntervalSince(lastAttempt[place] ?? .distantPast) >= Self.retrySeconds else { return }
        lastAttempt[place] = Date()
        let loader = FeedAdLoader()
        loaders[place] = loader
        let uid = user.uid
        let unit = user.role == .admin ? AdConfig.nativeTestID : AdConfig.nativeListID
        Task {
            guard await AdService.shared.prepare(for: user, allowPlus: user.role == .admin) else { loaders[place] = nil; return }
            loader.load(unitID: unit) { [weak self] ad in
                Task { @MainActor in
                    guard let self else { return }
                    self.loaders[place] = nil
                    if let ad { self.entries[place] = Entry(ad: ad, loadedAt: Date(), uid: uid) }
                }
            }
        }
    }
}
