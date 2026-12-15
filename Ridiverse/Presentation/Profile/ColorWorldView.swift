import SwiftUI

/// Seite „Farbwelt“: oben die vorgeschlagenen Welten, darunter die eigene Farbe (gerätelokal gespeichert).
/// Erreichbar im Profil über den Schnellzugriff „Farbwelt“ und über ☰ → Darstellung.
/// Ein Wechsel baut die Oberfläche neu auf (siehe `Appearance.swift`); danach öffnet sich diese Seite wieder von selbst.
struct ColorWorldView: View {
    @AppStorage(RVPalette.storageKey) private var raw = RVPalette.aurora.rawValue
    @AppStorage("rideverse.palette.customTick") private var customTick = 0
    @State private var pendingColor = Color(hex: RVPalette.customBrand)
    @StateObject private var hidesTabBar = TabBarHider()

    private var presets: [RVPalette] { RVPalette.allCases.filter { $0 != .custom } }
    private var customSelected: Bool { raw == RVPalette.custom.rawValue }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                RVSectionHeader(title: featureText("Vorschläge", "Suggestions"))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 3), spacing: RVSpacing.s) {
                    ForEach(presets) { palette in tile(title: palette.title, swatches: palette.swatches, brand: palette.brand, selected: palette.rawValue == raw) { choose(palette.rawValue) } }
                }
                .padding(.horizontal, RVSpacing.l)

                RVSectionHeader(title: featureText("Eigene Farbe", "Your own color"))
                VStack(spacing: RVSpacing.m) {
                    ColorPicker(featureText("Farbe wählen", "Pick a color"), selection: $pendingColor, supportsOpacity: false)
                        .font(.subheadline).foregroundColor(AppColor.textPrimary)
                    // Vorschau: so wirken Knopf und Akzent mit der gewählten Farbe.
                    HStack(spacing: RVSpacing.s) {
                        Capsule().fill(pendingColor).frame(height: 36)
                            .overlay(Text(featureText("Vorschau", "Preview")).font(.footnote.weight(.semibold)).foregroundColor(RVPalette.luminance(hexValue(pendingColor)) > 0.45 ? .black : .white))
                        Circle().fill(pendingColor).frame(width: 36, height: 36)
                    }
                    Button(action: applyCustomColor) {
                        Text(customSelected ? featureText("Farbe aktualisieren", "Update color") : featureText("Eigene Farbe verwenden", "Use my color"))
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.m)
                            .background(AppColor.brandGradient, in: Capsule()).foregroundColor(.white)
                    }
                    .buttonStyle(RVPressStyle(scale: 0.97))
                    Text(featureText("Die Farbe wird nur auf diesem Gerät gespeichert.", "The color is only stored on this device."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
                .padding(RVSpacing.m)
                .background(AppColor.surfaceElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(customSelected ? AppColor.accent : AppColor.glassBorder, lineWidth: customSelected ? 2 : 0.5))
                .padding(.horizontal, RVSpacing.l)
            }
            .padding(.vertical, RVSpacing.m)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Farbwelt", "Color world"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(title: String, swatches: [UInt32], brand: UInt32, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: RVSpacing.s) {
                HStack(spacing: -6) {
                    ForEach(swatches, id: \.self) { hex in
                        Circle().fill(Color(hex: hex)).frame(width: 20, height: 20).overlay(Circle().stroke(AppColor.surface, lineWidth: 1.5))
                    }
                }
                Text(title).font(.caption.weight(selected ? .semibold : .medium))
                    .foregroundColor(selected ? AppColor.textPrimary : AppColor.textSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.m)
            .background(AppColor.surfaceElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(selected ? Color(hex: brand) : AppColor.glassBorder, lineWidth: selected ? 2 : 0.5))
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func choose(_ value: String) {
        guard value != raw else { return }
        ProfileRouter.shared.reopenColorWorld = true
        withAnimation(RVMotion.settle) { raw = value }
    }

    private func hexValue(_ color: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return UInt32((Int(r * 255) << 16) | (Int(g * 255) << 8) | Int(b * 255))
    }

    private func applyCustomColor() {
        ProfileRouter.shared.reopenColorWorld = true
        UserDefaults.standard.set(Int(hexValue(pendingColor)), forKey: RVPalette.customKey)
        raw = RVPalette.custom.rawValue
        customTick += 1
    }
}
