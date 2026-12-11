import SwiftUI

/// Pflicht-Zustimmung zu Nutzungsbedingungen/Datenschutz auf Anmeldung, Registrierung und Profilabschluss, vor Kontoerstellung
/// (Apple-Vorgabe 1.2: Zustimmung muss vor Registrierung/Login kommen, nicht erst danach wie bisher `LegalConsentView`).
struct TermsAcceptanceRow: View {
    @Binding var accepted: Bool
    @Environment(\.openURL) private var openURL
    private let legalRoot = "https://cellystudio.de/rideverse"

    var body: some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            Button { accepted.toggle() } label: {
                Image(systemName: accepted ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundColor(accepted ? AppColor.accent : AppColor.textSecondary)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(acceptText))
            .accessibilityAddTraits(accepted ? [.isButton, .isSelected] : .isButton)
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                Text(acceptText)
                    .font(.footnote)
                    .foregroundColor(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture { accepted.toggle() }
                HStack(spacing: RVSpacing.l) {
                    Button(featureText("Nutzungsbedingungen lesen", "Read terms")) { open("nutzungsbedingungen") }
                    Button(featureText("Datenschutz lesen", "Read privacy policy")) { open("datenschutz") }
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.accent)
                if !accepted {
                    Text(featureText("Bitte stimm zuerst zu.", "Please agree first."))
                        .font(.caption)
                        .foregroundColor(AppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(RVSpacing.l)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(accepted ? AppColor.separator : AppColor.accent.opacity(0.4), lineWidth: 1))
    }

    private var acceptText: String {
        featureText("Ich akzeptiere die Nutzungsbedingungen und die Datenschutzerklärung.", "I accept the terms of use and the privacy policy.")
    }

    private func open(_ path: String) { if let url = URL(string: "\(legalRoot)/\(path)") { openURL(url) } }
}
