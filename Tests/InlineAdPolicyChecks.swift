import Foundation

@main struct Checks {
    static func main() {
        precondition(Set(InlineAdPlace.allCases.map(\.remoteKey)).count == InlineAdPlace.allCases.count)
        // Der Zweitaktkalender möchte in seinem Bereich keine Werbung.
        precondition(!InlineAdPlace.allCases.contains { $0.rawValue.contains("zweitakt") })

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
