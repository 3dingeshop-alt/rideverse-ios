import SwiftUI

/// A stable loading layout instead of an isolated spinner on an empty page.
struct ContentLoadingView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ProgressView(featureText("Inhalte werden geladen …", "Loading content …")).tint(AppColor.accent).font(.footnote).foregroundColor(AppColor.textSecondary)
            ForEach(0..<3) { _ in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 14).fill(AppColor.surfaceElevated).frame(width: 68, height: 68)
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4).fill(AppColor.surfaceElevated).frame(height: 12)
                        RoundedRectangle(cornerRadius: 4).fill(AppColor.surfaceElevated).frame(width: 120, height: 10)
                    }
                }.modifier(RVSkeletonPulse()).accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }.padding(20).padding(.top, 80).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Ruhiges Pulsieren der Platzhalter beim Laden; bei „Bewegung reduzieren“ stehen sie still.
private struct RVSkeletonPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(dimmed ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
            }
    }
}

struct RidiversePrimaryButton: View {
    let title: LocalizedStringKey
    var isLoading: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView().tint(AppColor.onBrand)
                } else {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(isEnabled ? AppColor.onBrand : AppColor.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            // V15: abgerundetes Rechteck wie Felder und Gruppen, satte Akzentfarbe ohne Verlauf (Kontrast in jeder Farbwelt).
            .background(isEnabled ? AppColor.pulse : AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle())
        .disabled(!isEnabled || isLoading)
    }
}

struct RidiverseSecondaryButton: View {
    let title: LocalizedStringKey
    var isEnabled: Bool = true
    var isDestructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundColor(isDestructive ? AppColor.error : AppColor.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }
}

struct RidiverseTextField: View {
    let label: LocalizedStringKey
    @Binding var text: String
    var isSecure: Bool = false
    var keyboardType: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .never

    var body: some View {
        Group {
            if isSecure {
                SecureField(label, text: $text)
            } else {
                TextField(label, text: $text)
                    .keyboardType(keyboardType)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(capitalization)
            }
        }
        .font(.body)
        .padding(.horizontal, RVSpacing.l)
        .frame(minHeight: 50)
        .background(AppColor.fieldGlass)
        .foregroundColor(AppColor.textPrimary)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }
}

/// Pill-Chip. Der Text bricht NIE um (lineLimit 1 + fixedSize), sodass z.B. "Simson" nie
/// buchstabenweise untereinander dargestellt wird.
struct RidiverseChip: View {
    let title: String
    var isSelected: Bool = false
    var onDark: Bool = true
    /// Größere Variante mit mindestens 44 pt Tippfläche (z. B. im Video-Editor), damit man nichts Falsches trifft.
    var large: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        Text(title)
            .font((large ? Font.subheadline : Font.footnote).weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, large ? RVSpacing.l : RVSpacing.m)
            .padding(.vertical, large ? 12 : 7)
            .foregroundColor(isSelected ? AppColor.onBrand : AppColor.textPrimary)
            .background(isSelected ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(onDark ? Color.black.opacity(0.45) : AppColor.surfaceRaised))
            .clipShape(Capsule())
            .contentShape(Capsule())
            .onTapGesture { action?() }
    }
}

struct VehicleCategoryChip: View {
    let category: VehicleCategory
    var isSelected: Bool = false
    var action: (() -> Void)? = nil

    var body: some View {
        RidiverseChip(title: category.localizedLabel, isSelected: isSelected, onDark: false, action: action)
    }
}

struct VehicleCategoryMultiSelectRow: View {
    @Binding var selected: Set<VehicleCategory>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VehicleCategory.allCases.filter { $0 != .other }) { category in
                    VehicleCategoryChip(category: category, isSelected: selected.contains(category)) {
                        if selected.contains(category) {
                            selected.remove(category)
                        } else {
                            selected.insert(category)
                        }
                    }
                }
                VehicleCategoryComingSoonChip()
            }
        }
    }
}

/// Menü-Inhalt: erst Gruppe (Elektrisch/Klassiker/Sonstige), dann Marke – als Untermenüs.
/// Gemeinsam genutzt von der Einzelauswahl und allen Filter-Menüs in der App.
@ViewBuilder
func vehicleCategoryMenuGroups(onSelect: @escaping (VehicleCategory) -> Void) -> some View {
    ForEach([VehicleCategory.electricGroup, VehicleCategory.classicGroup], id: \.self) { group in
        Menu(group.first?.groupLabel ?? "") {
            ForEach(group) { category in
                Button(category.localizedLabel) { onSelect(category) }
            }
        }
    }
    ForEach(VehicleCategory.otherGroup) { category in
        Button(category.localizedLabel) { onSelect(category) }
    }
}

/// Filter-Menü mit optionaler "Alle"-Wahl (Shop/Werkstatt/Feed): Knopf zeigt die aktuelle
/// Auswahl, das Menü selbst gruppiert die Marken wie `vehicleCategoryMenuGroups`.
struct VehicleCategoryFilterMenu: View {
    let selected: VehicleCategory?
    var allLabel: String = VehicleCategory.allVehiclesLabel
    let onSelect: (VehicleCategory?) -> Void

    var body: some View {
        Menu {
            Button(allLabel) { onSelect(nil) }
            vehicleCategoryMenuGroups { onSelect($0) }
        } label: {
            HStack(spacing: 5) {
                Text(selected?.localizedLabel ?? allLabel)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColor.textSecondary.opacity(0.1), in: Capsule())
        }
    }
}

/// Einzelauswahl (z.B. Garage-Dialog, Upload): genau eine Kategorie über ein Gruppen-Menü.
struct VehicleCategorySingleSelectRow: View {
    @Binding var selected: VehicleCategory

    var body: some View {
        Menu {
            vehicleCategoryMenuGroups { selected = $0 }
        } label: {
            HStack(spacing: 6) {
                Text(selected.localizedLabel)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, RVSpacing.m)
            .padding(.vertical, 9)
            .background(AppColor.textSecondary.opacity(0.1), in: Capsule())
        }
    }
}

/// Nicht auswählbarer Hinweis am Ende der Kategorie-Auswahl.
struct VehicleCategoryComingSoonChip: View {
    var body: some View {
        Text(String(localized: "vehicle_categories_coming_soon"))
            .font(.footnote)
            .foregroundColor(AppColor.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, RVSpacing.m)
            .padding(.vertical, 7)
            .overlay(Capsule().stroke(AppColor.textSecondary.opacity(0.4), lineWidth: 1))
            .accessibilityAddTraits(.isStaticText)
    }
}

struct EmptyStateView: View {
    let message: String
    var systemImage: String = "tray"

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .medium))
                .foregroundColor(AppColor.accent)
                .frame(width: 72, height: 72)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            Text(message)
                .font(.subheadline)
                .foregroundColor(AppColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .rvAppear() // V3: Leerzustand blendet sanft ein
    }
}

struct ErrorStateView: View {
    let message: String
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36))
                .foregroundColor(AppColor.error)
            Text(message)
                .font(.subheadline)
                .foregroundColor(AppColor.textSecondary)
                .multilineTextAlignment(.center)
            if let onRetry {
                RidiverseSecondaryButton(title: "Erneut versuchen", action: onRetry)
                    .frame(width: 220)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
