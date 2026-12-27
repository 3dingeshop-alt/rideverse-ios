import Foundation

@main struct Checks {
    static func main() {
        // Kurze Listen bleiben frei, sonst steht die Anzeige hinter dem achten Eintrag.
        precondition(InlineAdPolicy.anchorIndex(count: 0) == nil)
        precondition(InlineAdPolicy.anchorIndex(count: 8) == nil)
        precondition(InlineAdPolicy.anchorIndex(count: 9) == 7)
        precondition(InlineAdPolicy.anchorIndex(count: 300) == 7)
        precondition(Set(InlineAdPlace.allCases.map(\.remoteKey)).count == InlineAdPlace.allCases.count)

        let now: TimeInterval = 1_800_000_000
        precondition(!AdFreePassPolicy.isActive(until: 0, now: now))
        precondition(AdFreePassPolicy.isActive(until: now + 1, now: now))
        precondition(AdFreePassPolicy.isActive(until: now + AdFreePassPolicy.seconds, now: now))
        precondition(!AdFreePassPolicy.isActive(until: now, now: now))
        // Uhr zurückgestellt: kein Freibrief für Wochen.
        precondition(!AdFreePassPolicy.isActive(until: now + 30 * AdFreePassPolicy.seconds, now: now))
        print("Inline ad policy checks passed")
    }
}
