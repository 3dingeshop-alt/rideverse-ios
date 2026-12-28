import Foundation

/// Spielt einen Feed durch: Seiten nacheinander ansehen, Anzeigen wie der Pager hinter den nächsten Beitrag setzen.
@main struct Checks {
    static func positions(items: Int, settings: FeedAdSettings, shownBefore: Int = 0) -> [Int] {
        var policy = FeedAdPolicy(), today = shownBefore, pending: Int?, result: [Int] = [], loaded = false
        for number in 1...items {
            policy.itemSeen("v\(number)")
            if pending == nil, loaded, policy.shouldPlace(settings, shownToday: today) { pending = number + 1; loaded = false }
            if pending == nil, !loaded, policy.shouldLoad(settings, shownToday: today) { loaded = true }
            if pending == number { policy.adSeen(); today += 1; result.append(number); pending = nil }
        }
        return result
    }

    static func main() {
        precondition(positions(items: 40, settings: FeedAdSettings()) == [8, 18, 28, 38])
        precondition(positions(items: 200, settings: FeedAdSettings()).count == 8)
        precondition(positions(items: 200, settings: FeedAdSettings(), shownBefore: 7).count == 1)
        precondition(positions(items: 200, settings: FeedAdSettings(), shownBefore: 8).isEmpty)

        // Reiter „Beiträge“: eigene Standardwerte, auch wenn Remote Config leer ist.
        let posts = FeedAdSettings(first: 0, every: 0, perDay: 0, standard: FeedAdSettings(first: 5, every: 8, perDay: 5))
        precondition(positions(items: 100, settings: posts) == [5, 13, 21, 29, 37])

        // Zurückblättern zählt nicht.
        var policy = FeedAdPolicy()
        for _ in 0..<50 { policy.itemSeen("gleich") }
        precondition(policy.sinceLastAd == 1 && !policy.shouldLoad(FeedAdSettings(), shownToday: 0))

        // Fehlende oder unsinnige Werte aus Remote Config.
        precondition(FeedAdSettings(first: 0, every: 0, perDay: 0) == FeedAdSettings())
        let wild = FeedAdSettings(first: 1, every: 1, perDay: 99_999)
        precondition(wild.first == 5 && wild.every == 5 && wild.perDay == 1000)
        // Keine Grenze von 20 mehr: 30 am Tag vom Server gelten auch.
        precondition(FeedAdSettings(first: 8, every: 10, perDay: 30).perDay == 30)

        precondition(FeedAdPolicy.isEligible(isPlus: false, isChildOrUnknown: false))
        precondition(!FeedAdPolicy.isEligible(isPlus: true, isChildOrUnknown: false))
        precondition(!FeedAdPolicy.isEligible(isPlus: false, isChildOrUnknown: true))
        print("Feed ad policy checks passed")
    }
}
