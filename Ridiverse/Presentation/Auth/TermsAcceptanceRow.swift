import SwiftUI

/// Pflicht-Zustimmung zu Nutzungsbedingungen/Datenschutz direkt auf Registrierung/Profilabschluss, vor Kontoerstellung
/// (Apple-Vorgabe 1.2: Zustimmung muss vor Registrierung/Login kommen, nicht erst danach wie bisher `LegalConsentView`).
struct TermsAcceptanceRow: View {
    @Binding var accepted: Bool
    @Environment(\.openURL) private var openURL
    private let legalRoot = "https://cellystudio.de/rideverse"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $accepted) {
                Text(featureText("Ich akzeptiere die Nutzungsbedingungen und die Datenschutzerklärung.", "I accept the terms of use and the privacy policy."))
                    .font(.footnote)
                    .foregroundColor(AppColor.textPrimary)
            }
            .tint(AppColor.accent)
            HStack(spacing: 16) {
                Button(featureText("Nutzungsbedingungen lesen", "Read terms")) { open("nutzungsbedingungen") }
                Button(featureText("Datenschutz lesen", "Read privacy policy")) { open("datenschutz") }
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.accent)
        }
    }

    private func open(_ path: String) { if let url = URL(string: "\(legalRoot)/\(path)") { openURL(url) } }
}
