import SwiftUI

/// Werbe-Einwilligung nachträglich ändern (Pflicht in der EU). Erscheint nur, wenn Google für dieses Konto eine Auswahl verlangt.
struct AdConsentSection: View {
    let user: User
    @State private var available = false

    var body: some View {
        Section {
            if available {
                Button(featureText("Werbe-Einwilligung ändern", "Change ad consent")) {
                    Task { await AdService.shared.showPrivacyOptions() }
                }
                .foregroundStyle(AppColor.accent)
            }
        } header: {
            if available { Text(featureText("Werbung", "Ads")) }
        }
        .task { available = await AdService.shared.privacyOptionsRequired(for: user) }
    }
}
