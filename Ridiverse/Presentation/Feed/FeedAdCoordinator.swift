import SwiftUI
import FirebaseRemoteConfig
import GoogleMobileAds

/// Eine Seite des Pagers: Beitrag oder Anzeige. Anzeigen gibt es nur hier in der Darstellung, nie in `FeedItem` –
/// Likes, Aufrufe, Rangfolge und Nachladen sehen sie nicht.
enum FeedPage: Identifiable {
    case item(FeedItem)
    case ad(id: String, ad: GADNativeAd)

    static let adPrefix = "ad:"

    var id: String {
        switch self {
        case .item(let item): return item.id
        case .ad(let id, _): return id
        }
    }
}

/// Entscheidet, wann und hinter welchem Beitrag eine Anzeige steht. Eingeschaltet wird über Remote Config (`feed_ads_enabled`).
/// Admin-Konten sehen immer Googles Testanzeigen: zum Prüfen vor dem Einschalten, und damit nie jemand vom Team echte Anzeigen antippt.
@MainActor
final class FeedAdCoordinator: ObservableObject {
    /// Für Pager ohne Werbung (Videos im Profil).
    static let disabled = FeedAdCoordinator(allowed: false)

    /// Anzeige je Beitrag, hinter dem sie steht.
    @Published private var placed: [String: GADNativeAd] = [:]

    private let allowed: Bool
    private let loader = FeedAdLoader()
    private var policy = FeedAdPolicy()
    private var uid: String?
    private var ready: (ad: GADNativeAd, loadedAt: Date)?
    /// Gesetzte, aber noch nicht gesehene Anzeige.
    private var pendingAnchor: String?
    private var seenAnchors = Set<String>()
    private var loading = false
    private var lastAttempt = Date.distantPast
    private var configRequested = false

    private static let retrySeconds: TimeInterval = 60
    /// Google lässt geladene Anzeigen nach einer Stunde verfallen.
    private static let maxAge: TimeInterval = 55 * 60

    init(allowed: Bool = true) { self.allowed = allowed }

    func pages(_ items: [FeedItem]) -> [FeedPage] {
        guard !placed.isEmpty else { return items.map { .item($0) } }
        return items.flatMap { item -> [FeedPage] in
            guard let ad = placed[item.id] else { return [.item(item)] }
            return [.item(item), .ad(id: FeedPage.adPrefix + item.id, ad: ad)]
        }
    }

    /// Der Pager zeigt jetzt diese Seite.
    func pageShown(_ id: String, items: [FeedItem], user: User) {
        guard allowed, FeatureSwitch.feedAds else { return }
        if uid != user.uid { reset(for: user.uid) }
        requestConfig()
        if id.hasPrefix(FeedPage.adPrefix) { adShown(String(id.dropFirst(FeedPage.adPrefix.count))); return }

        policy.itemSeen(id)
        guard Self.isOffered(for: user), let index = items.firstIndex(where: { $0.id == id }) else { return }
        releaseStaleAnchor(currentIndex: index, items: items)
        // „24 Stunden ohne Werbung“: auch die schon gesetzte, noch nicht gesehene Anzeige verschwindet (sie steht immer weiter hinten).
        if AdFreePass.isActive(user.uid) {
            if let anchor = pendingAnchor { placed[anchor] = nil; pendingAnchor = nil }
            return
        }
        let settings = Self.settings
        // Testanzeigen der Admins zählen nicht gegen die Tagesgrenze, sonst ist nach acht Stück kein Prüfen mehr möglich.
        let today = user.role == .admin ? 0 : shownToday
        if policy.shouldPlace(settings, shownToday: today), pendingAnchor == nil, let ad = takeReadyAd(), index + 1 < items.count {
            let anchor = items[index + 1].id
            if placed[anchor] == nil { placed[anchor] = ad; pendingAnchor = anchor } else { ready = (ad, Date()) }
        }
        if policy.shouldLoad(settings, shownToday: today), pendingAnchor == nil, ready == nil { load(for: user) }
    }

    // MARK: - Zustand

    private func reset(for newUid: String) {
        uid = newUid
        policy = FeedAdPolicy()
        placed = [:]
        ready = nil
        pendingAnchor = nil
        seenAnchors = []
    }

    private func adShown(_ anchor: String) {
        guard seenAnchors.insert(anchor).inserted else { return }
        if pendingAnchor == anchor { pendingAnchor = nil }
        policy.adSeen()
        let defaults = UserDefaults.standard
        defaults.set(shownToday + 1, forKey: countKey)
        defaults.set(Self.today, forKey: dayKey)
    }

    /// Anderer Feed oder Sprung: Eine nie erreichte Anzeige darf die nächste nicht blockieren.
    private func releaseStaleAnchor(currentIndex: Int, items: [FeedItem]) {
        guard let anchor = pendingAnchor else { return }
        if let index = items.firstIndex(where: { $0.id == anchor }), index >= currentIndex { return }
        pendingAnchor = nil
    }

    private func takeReadyAd() -> GADNativeAd? {
        guard let entry = ready else { return nil }
        ready = nil
        return Date().timeIntervalSince(entry.loadedAt) < Self.maxAge ? entry.ad : nil
    }

    // MARK: - Laden

    private func load(for user: User) {
        guard !loading, Date().timeIntervalSince(lastAttempt) >= Self.retrySeconds,
              !EnergySaver.shared.warm, !EnergySaver.shared.active else { return }
        loading = true
        lastAttempt = Date()
        let owner = user.uid
        Task {
            guard await AdService.shared.prepare(for: user, allowPlus: user.role == .admin) else { loading = false; return }
            loader.load(unitID: Self.unitID(for: user)) { [weak self] ad in
                Task { @MainActor in
                    guard let self else { return }
                    self.loading = false
                    if let ad, self.uid == owner { self.ready = (ad, Date()) }
                }
            }
        }
    }

    // MARK: - Einstellungen

    /// Bekommt dieses Konto Anzeigen im Feed (unabhängig von „24 Stunden ohne Werbung“)?
    static func isOffered(for user: User) -> Bool {
        if user.role == .admin { return true }
        guard AdConfig.nativeFeedEnabled, RemoteConfig.remoteConfig()["feed_ads_enabled"].boolValue else { return false }
        return FeedAdPolicy.isEligible(isPlus: user.isPlus, isChildOrUnknown: AdService.ageFlags(for: user).1)
    }

    private static func unitID(for user: User) -> String {
        user.role == .admin ? AdConfig.nativeTestID : AdConfig.nativeFeedID
    }

    private static var settings: FeedAdSettings {
        let config = RemoteConfig.remoteConfig()
        return FeedAdSettings(first: config["feed_ads_first"].numberValue.intValue,
                              every: config["feed_ads_every"].numberValue.intValue,
                              perDay: config["feed_ads_per_day"].numberValue.intValue)
    }

    /// Einmal je Start; Firebase selbst fragt höchstens im eingestellten Abstand beim Server nach.
    private func requestConfig() {
        guard !configRequested else { return }
        configRequested = true
        RemoteConfig.remoteConfig().fetchAndActivate { _, _ in }
    }

    // MARK: - Tagesgrenze (je Konto auf diesem Gerät)

    private var countKey: String { "feed_ads_count_" + (uid ?? "") }
    private var dayKey: String { "feed_ads_day_" + (uid ?? "") }
    private static var today: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
    private var shownToday: Int {
        let defaults = UserDefaults.standard
        return defaults.string(forKey: dayKey) == Self.today ? defaults.integer(forKey: countKey) : 0
    }
}
