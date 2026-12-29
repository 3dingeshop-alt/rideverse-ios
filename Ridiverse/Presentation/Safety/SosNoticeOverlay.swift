import SwiftUI

/// Vollbild für wichtige SOS-Ergebnisse, die niemand übersehen darf (nicht gesendet, unterbrochen, noch nicht bestätigt).
struct SosNoticeOverlay: View {
    let icon: String
    let title: String
    let text: String
    let primary: String
    let primaryAction: () -> Void
    var secondary: String?
    var secondaryAction: () -> Void = {}

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            VStack(spacing: RVSpacing.l) {
                ScrollView {
                    VStack(spacing: RVSpacing.l) {
                        Image(systemName: icon).font(.system(.largeTitle).weight(.bold)).foregroundColor(AppColor.error).accessibilityHidden(true)
                        Text(title).font(.title.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                        Text(text).font(.body).foregroundColor(AppColor.textSecondary)
                    }
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, RVSpacing.xxxl * 2)
                }
                Button(primary, action: primaryAction).buttonStyle(SafetyPrimaryStyle())
                if let secondary {
                    Button(secondary, action: secondaryAction).font(.headline).foregroundColor(AppColor.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
            }
            .padding(RVSpacing.xxl)
        }
    }
}
