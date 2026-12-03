import SwiftUI

enum WorkshopSection: Hashable {
    case garage
    case repair
}

/// V14: „Werkstatt“ fasst Garage und Reparatur zusammen (Einstieg im eigenen Profil). Spiegel zu Android `WorkshopFrame`.
struct WorkshopView: View {
    @State var section: WorkshopSection = .garage

    var body: some View {
        VStack(spacing: RVSpacing.xs) {
            RVFilterBar(options: [
                (WorkshopSection.garage, "Garage"),
                (WorkshopSection.repair, featureText("Reparatur", "Repair")),
            ], selection: $section)
            switch section {
            case .garage: GarageView()
            case .repair: RepairView()
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Werkstatt", "Workshop"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
