import Foundation

/// Plätze für die kleine Anzeige in Listen. Jeder hat seinen eigenen Schalter in Remote Config und ist ohne Update abschaltbar.
/// Der Zweitakt-Bereich bleibt auf Wunsch des Zweitaktkalenders werbefrei (27.12.2026).
enum InlineAdPlace: String, CaseIterable {
    case clubs, garage

    var remoteKey: String { "list_ads_\(rawValue)_enabled" }
}
