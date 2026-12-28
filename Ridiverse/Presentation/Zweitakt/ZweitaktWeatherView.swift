import SwiftUI

/// Wettersymbol und Beschriftung zu den Angaben des Partners; unbekannte Symbole bekommen ein neutrales Zeichen.
enum ZweitaktWeather {
    static func symbolName(_ symbol: String) -> String {
        switch symbol {
        case "sonne": return "sun.max.fill"
        case "wolke": return "cloud.fill"
        case "regen": return "cloud.rain.fill"
        case "schnee": return "cloud.snow.fill"
        case "gewitter": return "cloud.bolt.rain.fill"
        case "nebel": return "cloud.fog.fill"
        default: return "cloud.sun.fill"
        }
    }

    /// „Do. 24.12.“ in der Sprache der App.
    static func dayTitle(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return iso }
        let output = DateFormatter()
        output.locale = Locale(identifier: featureText("de_DE", "en_GB"))
        output.dateFormat = "EEE d.M."
        return output.string(from: date)
    }

    static let attributionURL = URL(string: "https://open-meteo.com/")!
}

/// Wetterzeile der Terminkarte: großes Symbol, Temperatur, Beschreibung, Regen und Wind. Bei mehreren Tagen je Tag eine Spalte.
struct ZweitaktWeatherStrip: View {
    let days: [ZweitaktWeatherDay]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if days.count > 1 && !typeSize.isAccessibilitySize {
                HStack(spacing: 0) { ForEach(days.prefix(3), id: \.tag) { column($0) } }
            } else if let day = days.first {
                single(day)
            }
        }
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    private func single(_ day: ZweitaktWeatherDay) -> some View {
        HStack(spacing: RVSpacing.m) {
            icon(day).font(.title)
            VStack(alignment: .leading, spacing: 0) {
                temperature(day).font(.headline.weight(.heavy))
                if !day.text.isEmpty { Text(day.text).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1) }
            }
            Spacer(minLength: RVSpacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                if let rain = day.regen { Label("\(rain) %", systemImage: "drop.fill") }
                if let wind = day.wind { Label("\(wind) km/h", systemImage: "wind") }
            }
            .font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary).lineLimit(1)
        }
        .foregroundColor(AppColor.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(day))
    }

    private func column(_ day: ZweitaktWeatherDay) -> some View {
        VStack(spacing: 2) {
            Text(ZweitaktWeather.dayTitle(day.tag)).font(.caption2.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            icon(day).font(.title3).frame(height: 26)
            temperature(day).font(.subheadline.weight(.heavy))
            if let rain = day.regen { Label("\(rain) %", systemImage: "drop.fill").font(.caption2).foregroundColor(AppColor.textSecondary) }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .foregroundColor(AppColor.textPrimary)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(day))
    }

    private func icon(_ day: ZweitaktWeatherDay) -> some View {
        Image(systemName: ZweitaktWeather.symbolName(day.symbol)).foregroundColor(day.symbol == "sonne" ? AppColor.gold : AppColor.accent)
    }

    private func temperature(_ day: ZweitaktWeatherDay) -> Text {
        Text("\(day.max)°") + Text(" / \(day.min)°").foregroundColor(AppColor.textSecondary)
    }

    private func spoken(_ day: ZweitaktWeatherDay) -> String {
        featureText("Wetter \(ZweitaktWeather.dayTitle(day.tag)): \(day.text), \(day.min) bis \(day.max) Grad", "Weather \(ZweitaktWeather.dayTitle(day.tag)): \(day.text), \(day.min) to \(day.max) degrees")
    }
}

/// Wetterabschnitt im Termin: ein Eintrag je Tag mit Temperatur, Regenrisiko und Wind. Die Quelle (Open-Meteo, CC BY 4.0) steht dabei.
struct ZweitaktWeatherSection: View {
    let days: [ZweitaktWeatherDay]

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("Wetter zum Treffen", "Weather at the event")).font(.headline).foregroundColor(AppColor.textPrimary)
            if days.isEmpty {
                Text(featureText("Die Vorhersage erscheint hier etwa eine Woche vor dem Treffen.", "The forecast appears here about a week before the event."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            ForEach(days, id: \.tag) { day in
                HStack(spacing: RVSpacing.m) {
                    Image(systemName: ZweitaktWeather.symbolName(day.symbol)).font(.title3).foregroundColor(AppColor.accent).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ZweitaktWeather.dayTitle(day.tag)) · \(day.text.isEmpty ? "—" : day.text)")
                            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        Text(details(day)).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
            if !days.isEmpty {
                Link(destination: ZweitaktWeather.attributionURL) {
                    Text("Wetter: Open-Meteo.com (CC BY 4.0)").font(.caption2).foregroundColor(AppColor.textSecondary)
                }
            }
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func details(_ day: ZweitaktWeatherDay) -> String {
        var parts = ["\(day.min)° – \(day.max)°C"]
        if let rain = day.regen { parts.append(featureText("Regen \(rain) %", "Rain \(rain)%")) }
        if let wind = day.wind { parts.append("Wind \(wind) km/h") }
        return parts.joined(separator: " · ")
    }
}
