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
                balanceCard
                costCard(featureText("Serverkosten von gestern", "Yesterday's server costs"), firebase: "firebaseCents", video: "videoCents")
                costCard(featureText("Serverkosten insgesamt bisher", "Server costs so far"), firebase: "firebaseTotalCents", video: "videoTotalCents")
                Text(featureText("Wird täglich um 9 Uhr aktualisiert. Firebase in Euro, der Videoserver rechnet in US-Dollar ab. „–“ heißt: noch keine Daten.",
                                 "Updated daily at 9 am. Firebase in euros, the video server bills in US dollars. “–” means no data yet."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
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

    /// Zusammengekommen minus alle Serverkosten. Der Videoserver rechnet in US-Dollar ab; er zählt hier 1 : 1 als Euro.
    private var spent: Double? {
        guard costs["firebaseTotalCents"] != nil || costs["videoTotalCents"] != nil else { return nil }
        return costs.featureNumber("firebaseTotalCents") + costs.featureNumber("videoTotalCents")
    }

    private var balanceCard: some View {
        let balance: Double? = total.flatMap { raised in spent.map { raised - $0 } }
        let isMinus = (balance ?? 0) < 0
        return FeatureCard(title: isMinus ? featureText("Im Minus", "In the red") : featureText("Verfügbares Guthaben", "Available balance")) {
            Text(balance.map { money($0) } ?? "–")
                .font(.largeTitle.weight(.black))
                .foregroundColor(isMinus ? AppColor.error : AppColor.accent)
            HStack { Text(featureText("Zusammengekommen", "Raised")); Spacer(); Text(total.map { money($0) } ?? "…").monospacedDigit() }
            HStack { Text(featureText("Ausgegeben (ungefähr)", "Spent (approx.)")); Spacer(); Text(spent.map { money($0) } ?? "–").monospacedDigit() }
        }
    }

    private func money(_ cents: Double, _ currency: String = "EUR") -> String { (cents / 100).formatted(.currency(code: currency)) }

    private func costCard(_ title: String, firebase: String, video: String) -> some View {
        FeatureCard(title: title) {
            line("Firebase", firebase, "EUR")
            line(featureText("Videoserver", "Video server"), video, "USD")
        }
    }

    private func line(_ title: String, _ key: String, _ currency: String) -> some View {
        HStack { Text(title); Spacer(); Text(costs[key] == nil ? "–" : money(costs.featureNumber(key), currency)).monospacedDigit() }
    }
}
