import Foundation

/// Plätze für die kleine Anzeige in Listen. Jeder hat seinen eigenen Schalter in Remote Config und ist ohne Update abschaltbar.
enum InlineAdPlace: String, CaseIterable {
    case zweitakt, clubs, garage

    var remoteKey: String { "list_ads_\(rawValue)_enabled" }
}

/// Reine Logik, geprüft in `Tests/InlineAdPolicyChecks.swift`.
enum InlineAdPolicy {
    /// So viele Termine stehen mindestens vor der Anzeige.
    static let entriesBefore = 8

    /// Stelle des Eintrags, hinter dem die Anzeige steht. Danach muss noch etwas kommen; kurze Listen bleiben frei.
    static func anchorIndex(count: Int) -> Int? { count > entriesBefore ? entriesBefore - 1 : nil }
}
