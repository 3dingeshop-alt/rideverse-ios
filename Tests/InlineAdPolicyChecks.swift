import Foundation

@main struct Checks {
    static func main() {
        precondition(Set(InlineAdPlace.allCases.map(\.remoteKey)).count == InlineAdPlace.allCases.count)
        // Der Zweitaktkalender möchte in seinem Bereich keine Werbung.
        precondition(!InlineAdPlace.allCases.contains { $0.rawValue.contains("zweitakt") })
        print("Inline ad policy checks passed")
    }
}
