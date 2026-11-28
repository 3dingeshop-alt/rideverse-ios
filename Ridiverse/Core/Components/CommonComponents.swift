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
                }.accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }.padding(20).padding(.top, 80).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            .background(isEnabled ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceElevated))
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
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
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, lineWidth: 0.5))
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
        .padding(.horizontal, RVSpacing.m + 2)
        .frame(minHeight: 46)
        .background(AppColor.surfaceElevated)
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
            .background(isSelected ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(onDark ? Color.black.opacity(0.45) : AppColor.surfaceElevated))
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
                ForEach(VehicleCategory.allCases) { category in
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

/// Einzelauswahl (z.B. Garage-Dialog, Upload): genau eine Kategorie.
struct VehicleCategorySingleSelectRow: View {
    @Binding var selected: VehicleCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VehicleCategory.allCases) { category in
                    VehicleCategoryChip(category: category, isSelected: selected == category) {
                        selected = category
                    }
                }
                VehicleCategoryComingSoonChip()
            }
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
                .font(.system(size: 34, weight: .light))
                .foregroundColor(AppColor.textSecondary)
                .frame(width: 72, height: 72)
                .background(AppColor.surfaceElevated, in: Circle())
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
