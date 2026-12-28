import Foundation

/// Anzeigetexte eines Termins in der Sprache der App. Es wird nur gezeigt, was der Zweitaktkalender liefert.
extension ZweitaktEvent {
    /// Monat im Datumsblock.
    var monthLabel: String {
        let english = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let index = (Int(startDate.dropFirst(5).prefix(2)) ?? 0) - 1
        return english.indices.contains(index) ? featureText(monthShort, english[index]) : monthShort
    }

    private var isMultiDay: Bool { endDate != nil && endDate != startDate }

    /// „Sa“ bzw. bei mehreren Tagen „Fr–So“.
    var weekdayLabel: String? {
        guard let first = ZweitaktDates.weekday(startDate) else { return nil }
        guard isMultiDay, let endDate, let last = ZweitaktDates.weekday(endDate) else { return first }
        return first + "–" + last
    }

    /// „ab 10:00 Uhr“; nil, wenn der Partner keine Uhrzeit angibt.
    var timeText: String? { startTime.map { featureText("ab \($0) Uhr", "from \($0)") } }

    /// Zeile der Terminkarte: „Sa, 29.05. · ab 10:00 Uhr“ bzw. „Fr, 28.05. – So, 30.05.“.
    var rowDateText: String {
        let days: String? = ZweitaktDates.shortRange(startDate, endDate ?? startDate)
        return [days, timeText].compactMap { $0 }.joined(separator: " · ")
    }

    var typeLabel: String {
        switch typ {
        case "ausfahrt": return featureText("Ausfahrt", "Group ride")
        case "cross": return "Cross"
        case "festival": return "Festival"
        default: return featureText("Treffen", "Meet")
        }
    }

    /// Eigenes Zeichen nur für Arten, die vom gewöhnlichen Treffen abweichen.
    var typeSymbol: String? {
        switch typ {
        case "ausfahrt": return "road.lanes"
        case "cross": return "flag.checkered"
        case "festival": return "music.note"
        default: return nil
        }
    }

    var statusLabel: String { status == "bestaetigt" ? featureText("Bestätigt", "Confirmed") : featureText("Erwartet", "Expected") }

    var admissionLabel: String {
        switch eintritt {
        case "kostenlos": return featureText("Eintritt kostenlos", "Free entry")
        case "kostenpflichtig":
            guard let preis, !preis.isEmpty else { return featureText("Eintritt kostenpflichtig", "Paid entry") }
            return featureText("Eintritt: \(preis)", "Entry: \(preis)")
        default: return featureText("Eintritt unbekannt", "Entry fee unknown")
        }
    }

    /// Suche: Jedes Wort muss passen. Zahlen gelten als Anfang der Postleitzahl, zusammen mit weiteren Wörtern auch als Teil des Namens.
    /// Groß-/Kleinschreibung und Umlautpunkte spielen keine Rolle.
    func matches(words: [String]) -> Bool {
        words.allSatisfy { word in
            if word.allSatisfy(\.isNumber) {
                return plz.hasPrefix(word) || (words.count > 1 && name.contains(word))
            }
            return [name, ort, bundesland].contains { $0.localizedStandardContains(word) }
        }
    }
}
