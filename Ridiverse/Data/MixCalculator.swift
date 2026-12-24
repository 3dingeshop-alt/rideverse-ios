import Foundation

/// Zweitakt-Gemisch: Öl im Verhältnis 1 : `ratio` zum Benzin. Rein rechnerisch, ohne Netz.
enum MixCalculator {
    static let presets = [25, 33, 50]
    static let ratioRange = 10.0...200.0
    static let fuelRange = 0.0...1000.0

    static func oilMilliliters(fuelLiters: Double, ratio: Double) -> Double? {
        guard fuelLiters > 0, fuelRange.contains(fuelLiters), ratioRange.contains(ratio) else { return nil }
        return fuelLiters * 1000 / ratio
    }

    /// Nimmt Komma und Punkt.
    static func number(_ text: String) -> Double? {
        let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
}
