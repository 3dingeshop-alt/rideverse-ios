import SwiftUI

/// Literpreis wie auf der Anzeigetafel: dunkles Feld, leuchtende Ziffern, die dritte Stelle hochgestellt. Gilt in hell und dunkel.
struct PriceBoard: View {
    let price: Double?
    var highlighted = false

    private var parts: (String, String) {
        guard let price else { return ("-,--", "") }
        let digits = String(format: "%.3f", price).replacingOccurrences(of: ".", with: ",")
        return (String(digits.dropLast()), String(digits.suffix(1)))
    }

    var body: some View {
        let digits = parts
        HStack(alignment: .top, spacing: 1) {
            Text(digits.0).font(.system(size: 26, weight: .bold, design: .monospaced))
            Text(digits.1).font(.system(size: 15, weight: .bold, design: .monospaced))
            Text("€").font(.system(size: 14, weight: .semibold)).padding(.leading, 2).padding(.top, 10)
        }
        // Anzeigetafel: bewusst feste Farben, unabhängig vom App-Design.
        .foregroundColor(highlighted ? Color(red: 0.45, green: 1.0, blue: 0.55) : Color(red: 1.0, green: 0.78, blue: 0.25))
        .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
        .background(Color(red: 0.05, green: 0.06, blue: 0.07), in: RoundedRectangle(cornerRadius: RVRadius.s))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(price == nil ? featureText("Kein Preis", "No price") : digits.0 + digits.1 + " Euro")
    }
}
