import Foundation

/// Laufzeit von „1 Stunde ohne Werbung“ im Videofeed. Reine Logik, geprüft in `Tests/InlineAdPolicyChecks.swift`.
enum AdFreePassPolicy {
    static let seconds: TimeInterval = 60 * 60

    /// Nie länger als eine Stunde ab jetzt: Eine vorgestellte und wieder zurückgestellte Uhr verlängert nichts.
    static func isActive(until: TimeInterval, now: TimeInterval) -> Bool { until > now && until - now <= seconds }
}

/// Gemerkte Freischaltung je Konto auf diesem Gerät. Es geht nur um die Anzeige, nicht um Rechte oder Geld – deshalb ohne Server.
enum AdFreePass {
    private static func key(_ uid: String) -> String { "ad_free_until_" + uid }

    static func until(_ uid: String) -> Date? {
        let value = UserDefaults.standard.double(forKey: key(uid))
        return AdFreePassPolicy.isActive(until: value, now: Date().timeIntervalSince1970) ? Date(timeIntervalSince1970: value) : nil
    }

    static func isActive(_ uid: String) -> Bool { until(uid) != nil }

    static func start(_ uid: String) {
        UserDefaults.standard.set(Date().timeIntervalSince1970 + AdFreePassPolicy.seconds, forKey: key(uid))
    }
}
