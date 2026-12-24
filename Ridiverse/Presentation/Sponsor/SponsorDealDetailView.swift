import SwiftUI
import UIKit

/// Ein Vorteil: Beschreibung, Code anzeigen/kopieren, Link zum Shop. Erst „Code anzeigen“ zählt als Einlösung.
struct SponsorDealDetailView: View {
    let deal: SponsorDeal
    let onClaimed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var code: String?
    @State private var busy = false
    @State private var toast: String?
    @State private var errorToast: String?

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        HStack(spacing: RVSpacing.s) {
                            AdTag()
                            Text(deal.sponsorName).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        }
                        Text(deal.title).font(RVType.person).foregroundColor(AppColor.textPrimary)
                        if !deal.description.isEmpty {
                            Text(deal.description).font(.body).foregroundColor(AppColor.textPrimary)
                        }
                        Text(SponsorDealText.validity(deal)).font(.footnote).foregroundColor(AppColor.textSecondary)
                        codeArea
                        if let url = SponsorLink.url(deal.linkUrl) {
                            RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Zum Shop", "Visit shop"))) { openURL(url) }
                        }
                        Text(featureText("Es gelten die Bedingungen des Partners.", "The partner's terms apply."))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(RVSpacing.l)
                }
            }
            .navigationTitle(featureText("Vorteil", "Deal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(featureText("Schließen", "Close")) { dismiss() }
                }
            }
        }
        .rideverseAppearance()
        .toast($toast)
        .toast($errorToast, isError: true)
    }

    @ViewBuilder
    private var codeArea: some View {
        if let code {
            HStack(spacing: RVSpacing.m) {
                Text(code)
                    .font(RVType.number).foregroundColor(AppColor.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .textSelection(.enabled)
                Spacer(minLength: RVSpacing.s)
                RVIconButton(icon: "doc.on.doc", label: featureText("Code kopieren", "Copy code")) {
                    UIPasteboard.general.string = code
                    toast = featureText("Code kopiert.", "Code copied.")
                }
            }
            .rvCard()
        } else {
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Code anzeigen", "Show code")), isLoading: busy) {
                Task { await reveal() }
            }
        }
    }

    @MainActor private func reveal() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            code = try await SponsorDealRepository().claim(dealId: deal.id)
            onClaimed()
        } catch {
            errorToast = SponsorErrorText.deal(error)
        }
    }
}
