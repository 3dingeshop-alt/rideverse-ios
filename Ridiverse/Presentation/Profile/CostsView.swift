import SwiftUI
import FirebaseFunctions

/// Nur Anzeige: was zusammengekommen ist und was der Betrieb gestern gekostet hat. Kein Link, keine Kaufmöglichkeit.
struct CostsView: View {
    @State private var total: Double?
    @State private var costs: [String: Any] = [:]
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                FeatureCard(title: featureText("Bisher zusammengekommen", "Raised so far")) {
                    Text(total.map(money) ?? "…").font(.largeTitle.weight(.black)).foregroundColor(AppColor.accent)
                }
                FeatureCard(title: featureText("Serverkosten von gestern", "Yesterday's server costs")) {
                    if costs.isEmpty {
                        Text(featureText("Die Kosten werden noch nicht automatisch erfasst.", "Costs are not recorded automatically yet."))
                            .font(.subheadline).foregroundColor(AppColor.textSecondary)
                    } else {
                        line("Firebase", costs.featureNumber("firebaseCents"))
                        line(featureText("Videoserver", "Video server"), costs.featureNumber("videoCents"))
                        Text(costs.featureString("date")).font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                }
            }.padding(RVSpacing.xl)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Kosten", "Costs")).navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                let data = try await Functions.functions(region: "europe-west3").httpsCallable("getCommunityFinances").call().data as? [String: Any] ?? [:]
                total = data.featureNumber("totalCents")
                costs = data.featureRecord("costs")
            } catch { message = error.localizedDescription }
        }
        .toast($message)
    }

    private func money(_ cents: Double) -> String { (cents / 100).formatted(.currency(code: "EUR")) }
    private func line(_ title: String, _ cents: Double) -> some View {
        HStack { Text(title); Spacer(); Text(money(cents)).monospacedDigit() }
    }
}
