import SwiftUI

/// Gemischrechner für Zweitakter: Liter Benzin und Verhältnis → Milliliter Öl. Funktioniert ohne Netz.
struct MixCalculatorView: View {
    /// 0 = eigenes Verhältnis.
    @AppStorage("rideverse.mix.ratio") private var preset = 50
    @AppStorage("rideverse.mix.customRatio") private var customRatio = "40"
    @State private var liters = "5"
    @FocusState private var typing: Bool

    private var ratio: Double? { preset == 0 ? MixCalculator.number(customRatio) : Double(preset) }
    private var fuel: Double? { MixCalculator.number(liters) }
    private var oil: Double? {
        guard let fuel, let ratio else { return nil }
        return MixCalculator.oilMilliliters(fuelLiters: fuel, ratio: ratio)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                result
                RVSectionHeader(title: featureText("Benzin in Litern", "Petrol in litres"))
                RVGroup {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        TextField(featureText("Liter", "Litres"), text: $liters)
                            .keyboardType(.decimalPad).focused($typing)
                            .font(RVType.number).foregroundColor(AppColor.textPrimary)
                        HStack(spacing: RVSpacing.s) {
                            ForEach([1, 2, 5, 10], id: \.self) { value in
                                chip("\(value) l", selected: fuel == Double(value)) { liters = "\(value)"; typing = false }
                            }
                        }
                    }
                    .padding(RVSpacing.l)
                }
                RVSectionHeader(title: featureText("Verhältnis Öl : Benzin", "Oil to petrol ratio"))
                RVGroup {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        HStack(spacing: RVSpacing.s) {
                            ForEach(MixCalculator.presets, id: \.self) { value in
                                chip("1 : \(value)", selected: preset == value) { preset = value; typing = false }
                            }
                            chip(featureText("Eigenes", "Custom"), selected: preset == 0) { preset = 0 }
                        }
                        if preset == 0 {
                            HStack(spacing: RVSpacing.s) {
                                Text("1 :").font(RVType.number).foregroundColor(AppColor.textSecondary)
                                TextField("40", text: $customRatio)
                                    .keyboardType(.decimalPad).focused($typing)
                                    .font(RVType.number).foregroundColor(AppColor.textPrimary)
                            }
                        }
                    }
                    .padding(RVSpacing.l)
                }
                Text(featureText("Beim Nachtanken nur das neu getankte Benzin eingeben – der Rest im Tank ist schon gemischt. Maßgeblich ist das Verhältnis, das der Hersteller deines Motors vorgibt.",
                                 "When refilling, enter only the petrol you just added – what is left in the tank is already mixed. Use the ratio your engine maker specifies."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Gemischrechner", "Mix calculator"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(featureText("Fertig", "Done")) { typing = false }
            }
        }
    }

    private var oilText: String {
        guard let oil else { return "– ml" }
        let digits = oil < 100 ? 1 : 0
        return ShareCard.decimal(oil, digits: digits) + " ml"
    }

    private var result: some View {
        VStack(spacing: RVSpacing.xs) {
            Text(oilText)
                .font(RVType.display).monospacedDigit().foregroundColor(AppColor.accent)
            Text(featureText("Zweitaktöl dazugeben", "of two-stroke oil to add"))
                .font(.subheadline).foregroundColor(AppColor.textSecondary)
            if oil == nil {
                Text(featureText("Bitte Liter und ein Verhältnis zwischen 1 : 10 und 1 : 200 eingeben.", "Enter litres and a ratio between 1:10 and 1:200."))
                    .font(.caption).foregroundColor(AppColor.warning).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(RVSpacing.xl)
        .accessibilityElement(children: .combine)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? AppColor.pulse : AppColor.surfaceRaised, in: Capsule())
        }
        .buttonStyle(RVPressStyle(scale: 0.94))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
