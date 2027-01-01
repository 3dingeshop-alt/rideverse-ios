import Foundation

/// Zahlen und Daten folgen der Sprache der App, nicht der Region des Handys (sonst „1.7 km“ und „11/15/2026“ im Deutschen).
var rvLocale: Locale { Locale(identifier: featureText("de_DE", "en_US")) }
