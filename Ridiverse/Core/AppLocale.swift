import Foundation

/// Zahlen und Daten folgen der Sprache der App, nicht der Region des Handys (sonst „1.7 km“ und „11/15/2026“ im Deutschen).
var rvLocale: Locale { Locale(identifier: featureText("de_DE", "en_US")) }

/// Alter eines Beitrags: „vor 5 Min.“, „vor 3 Std.“, „vor 2 Tg.“, ab einer Woche das Datum.
func rvPostAge(_ millis: Int64) -> String {
    let minutes = Int(max(0, Double(Int64.nowMillis - millis) / 60_000))
    if minutes < 1 { return featureText("gerade eben", "just now") }
    if minutes < 60 { return featureText("vor \(minutes) Min.", "\(minutes)m ago") }
    if minutes < 1_440 { return featureText("vor \(minutes / 60) Std.", "\(minutes / 60)h ago") }
    if minutes < 10_080 { return featureText("vor \(minutes / 1_440) Tg.", "\(minutes / 1_440)d ago") }
    return Date(timeIntervalSince1970: Double(millis) / 1000).formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: rvLocale))
}
