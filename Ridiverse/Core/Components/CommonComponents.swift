import SwiftUI

/// A stable loading layout instead of an isolated spinner on an empty page.
struct ContentLoadingView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ProgressView(featureText("Inhalte werden geladen …", "Loading content …")).tint(AppColor.volt).font(.footnote).foregroundColor(AppColor.onDarkMuted)
            ForEach(0..<3) { _ in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 14).fill(AppColor.surfaceDarkAlt).frame(width: 68, height: 68)
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4).fill(AppColor.surfaceDarkAlt).frame(height: 12)
                        RoundedRectangle(cornerRadius: 4).fill(AppColor.surfaceDarkAlt).frame(width: 120, height: 10)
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
                        .foregroundColor(isEnabled ? AppColor.onBrand : AppColor.onDarkMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(isEnabled ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceDarkAlt))
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        }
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
                .foregroundColor(isDestructive ? AppColor.error : AppColor.onDark)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(isDestructive ? AppColor.error.opacity(0.6) : AppColor.onDarkMuted.opacity(0.5), lineWidth: 1)
                )
        }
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
        .padding(14)
        .background(AppColor.surfaceDarkAlt)
        .foregroundColor(AppColor.onDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Pill-Chip. Der Text bricht NIE um (lineLimit 1 + fixedSize), sodass z.B. "Simson" nie
/// buchstabenweise untereinander dargestellt wird.
struct RidiverseChip: View {
    let title: String
    var isSelected: Bool = false
    var onDark: Bool = true
    var action: (() -> Void)? = nil

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundColor(isSelected ? AppColor.onBrand : AppColor.onDark)
            .background(isSelected ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(onDark ? Color.black.opacity(0.45) : AppColor.surfaceDarkAlt))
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
            .font(.subheadline)
            .foregroundColor(AppColor.onDarkMuted)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .overlay(Capsule().stroke(AppColor.onDarkMuted.opacity(0.4), lineWidth: 1))
            .accessibilityAddTraits(.isStaticText)
    }
}

struct EmptyStateView: View {
    let message: String
    var systemImage: String = "tray"

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundColor(AppColor.onDarkMuted)
            Text(message)
                .font(.subheadline)
                .foregroundColor(AppColor.onDarkMuted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .foregroundColor(AppColor.onDarkMuted)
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
