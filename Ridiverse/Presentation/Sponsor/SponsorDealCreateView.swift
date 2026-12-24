import SwiftUI

/// Neuer Vorteil. Die Prüfungen spiegeln `createSponsorDeal`; verbindlich entscheidet der Server.
struct SponsorDealCreateView: View {
    let onCreated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""
    @State private var code = ""
    @State private var link = ""
    @State private var days = 30
    @State private var maxText = "100"
    @State private var busy = false
    @State private var errorToast: String?

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: RVSpacing.m) {
                        Text(featureText("Nur für echte Waren und Leistungen (z. B. Teile, Reifen, Werkstatt), nicht für digitale Inhalte. Alle sehen den Vorteil als „Anzeige“.",
                                         "Only for physical goods and services (parts, tyres, workshop), not for digital content. Everyone sees the deal labelled “Ad”."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Titel (3–60 Zeichen)", "Title (3–60 characters)")), text: $title, capitalization: .sentences)
                        TextField(featureText("Beschreibung und Bedingungen (bis 300 Zeichen)", "Description and terms (up to 300 characters)"), text: $text, axis: .vertical)
                            .lineLimit(2...6)
                            .font(.body).foregroundColor(AppColor.textPrimary)
                            .padding(RVSpacing.l)
                            .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        RidiverseTextField(label: LocalizedStringKey(featureText("Code (3–40: A–Z, 0–9, - _ .)", "Code (3–40: A–Z, 0–9, - _ .)")), text: $code, capitalization: .characters)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Link zum Shop (https://…, optional)", "Shop link (https://…, optional)")), text: $link, keyboardType: .URL)
                        Stepper(featureText("Laufzeit in Tagen: ", "Runs for days: ") + "\(days)", value: $days, in: 1...90)
                            .font(.subheadline).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Wie oft einlösbar (1–100.000)", "Number of redemptions (1–100,000)"))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                        RidiverseTextField(label: LocalizedStringKey(featureText("Kontingent", "Quota")), text: $maxText, keyboardType: .numberPad)
                        RidiversePrimaryButton(title: LocalizedStringKey(featureText("Vorteil anlegen", "Create deal")), isLoading: busy,
                                               isEnabled: trimmed(title).count >= 3 && trimmed(code).count >= 3) {
                            Task { await create() }
                        }
                    }
                    .padding(RVSpacing.l)
                }
            }
            .navigationTitle(featureText("Neuer Vorteil", "New deal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(featureText("Abbrechen", "Cancel")) { dismiss() }
                }
            }
        }
        .rideverseAppearance()
        .toast($errorToast, isError: true)
    }

    @MainActor private func create() async {
        guard !busy else { return }
        let cleanTitle = trimmed(title), cleanText = trimmed(text), cleanCode = trimmed(code), cleanLink = trimmed(link)
        if cleanTitle.count > 60 { errorToast = SponsorErrorText.dealReason("INVALID_TITLE"); return }
        if cleanText.count > 300 { errorToast = SponsorErrorText.dealReason("INVALID_DESCRIPTION"); return }
        if cleanCode.range(of: "^[A-Za-z0-9_.-]{3,40}$", options: .regularExpression) == nil {
            errorToast = SponsorErrorText.dealReason("INVALID_CODE"); return
        }
        if !cleanLink.isEmpty, SponsorLink.url(cleanLink) == nil { errorToast = SponsorErrorText.dealReason("INVALID_LINK"); return }
        guard let maxClaims = Int(trimmed(maxText)), (1...100_000).contains(maxClaims) else {
            errorToast = SponsorErrorText.dealReason("INVALID_MAX"); return
        }
        busy = true
        defer { busy = false }
        do {
            try await SponsorDealRepository().create(SponsorDealDraft(
                title: cleanTitle, description: cleanText, code: cleanCode, linkUrl: cleanLink, days: days, maxClaims: maxClaims))
            onCreated()
            dismiss()
        } catch {
            errorToast = SponsorErrorText.deal(error)
        }
    }
}
