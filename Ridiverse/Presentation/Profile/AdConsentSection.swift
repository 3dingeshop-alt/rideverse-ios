import SwiftUI

/// Werbe-Einwilligung nachträglich ändern (Pflicht in der EU). Die Einstellungsseite zeigt den Abschnitt nur,
/// wenn Google für dieses Konto eine Auswahl verlangt (`AdService.privacyOptionsRequired`).
struct AdConsentSection: View {
    var body: some View {
        Section(featureText("Werbung", "Ads")) {
            Button(featureText("Werbe-Einwilligung ändern", "Change ad consent")) {
                Task { await AdService.shared.showPrivacyOptions() }
            }
            .foregroundStyle(AppColor.accent)
        }
    }
}
