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

/// Kurzform für die Terminzeile: Symbol und Höchsttemperatur des ersten Tages.
struct ZweitaktWeatherChip: View {
    let day: ZweitaktWeatherDay
    var body: some View {
        Label("\(day.max)°", systemImage: ZweitaktWeather.symbolName(day.symbol))
            .foregroundColor(AppColor.accent)
            .accessibilityLabel(featureText("Wetter: \(day.text), bis \(day.max) Grad", "Weather: \(day.text), up to \(day.max) degrees"))
    }
}

/// Wetterabschnitt im Termin: ein Eintrag je Tag mit Temperatur, Regenrisiko und Wind. Die Quelle (Open-Meteo, CC BY 4.0) steht dabei.
struct ZweitaktWeatherSection: View {
    let days: [ZweitaktWeatherDay]

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("Wetter zum Treffen", "Weather at the event")).font(.headline).foregroundColor(AppColor.textPrimary)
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
            Link(destination: ZweitaktWeather.attributionURL) {
                Text("Wetter: Open-Meteo.com (CC BY 4.0)").font(.caption2).foregroundColor(AppColor.textSecondary)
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
