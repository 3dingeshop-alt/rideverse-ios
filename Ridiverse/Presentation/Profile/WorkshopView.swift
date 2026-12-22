import SwiftUI

enum WorkshopSection: Hashable {
    case garage
    case repair
    case missing
}

/// V14: „Werkstatt“ fasst Garage und Reparatur zusammen (Einstieg im eigenen Profil). Spiegel zu Android `WorkshopFrame`.
struct WorkshopView: View {
    @State var section: WorkshopSection = .garage
    @EnvironmentObject private var auth: AuthViewModel
    private var missingEnabled: Bool { FeatureSwitch.vehicleSearchEnabled(for: auth.currentUser?.role) }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: RVSpacing.xxxl) {
                    tab(.garage, "Garage")
                    tab(.repair, featureText("Reparatur", "Repair"))
                    if missingEnabled { tab(.missing, featureText("Vermisst", "Missing")) }
                }
                if isPresented {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left").font(.title3.weight(.semibold)).foregroundColor(AppColor.textPrimary).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel(featureText("Zurück", "Back"))
                        Spacer()
                    }
                }
            }
            .frame(height: 44)
            .padding(.horizontal, RVSpacing.s)
            switch section {
            case .garage: GarageView()
            case .repair: RepairView()
            case .missing: if missingEnabled { VehicleSearchListView() } else { GarageView() }
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func tab(_ value: WorkshopSection, _ title: String) -> some View {
        Button { section = value } label: {
            VStack(spacing: RVSpacing.xs) {
                Text(title).font(.headline).foregroundColor(section == value ? AppColor.textPrimary : AppColor.textSecondary)
                Capsule().fill(section == value ? AppColor.accent : Color.clear).frame(width: 28, height: 3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == value ? [.isButton, .isSelected] : .isButton)
    }
}
