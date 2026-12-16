import SwiftUI

/// Einmalige Ankündigung je Konto (Stand 16.12.2026): SOS-Benachrichtigungen per E-Mail enden ab 2027, Kontakte brauchen dann die App.
enum SosMailNotice {
    static func key(_ uid: String) -> String { "notice.sos-mail-end-2027." + uid }
}

struct SosMailNoticeView: View {
    let openContacts: () -> Void
    let done: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: RVSpacing.l) {
                Image(systemName: "bell.badge.fill").font(.system(size: 34)).foregroundColor(AppColor.accent)
                    .frame(width: 72, height: 72).background(AppColor.accentSoft, in: Circle())
                Text(featureText("SOS: E-Mails enden 2027", "SOS: emails end in 2027")).font(.title3.bold()).multilineTextAlignment(.center)
                Text(featureText("Ab nächstem Jahr verschicken wir SOS-Meldungen nicht mehr per E-Mail. Deine Notfallkontakte brauchen dann die RideVerse-App, um deinen Alarm zu bekommen.\n\nSag ihnen am besten jetzt schon Bescheid.",
                                 "From next year on we will no longer send SOS alerts by email. Your emergency contacts will need the RideVerse app to receive your alert.\n\nBest tell them now."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                Button(action: done) {
                    Text(featureText("Verstanden", "Got it")).font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).padding(.vertical, 14).background(AppColor.pulse, in: Capsule())
                }
                Button(featureText("Meine Notfallkontakte ansehen", "View my emergency contacts"), action: openContacts)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
            }
            .padding(RVSpacing.xl)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
            .foregroundColor(AppColor.textPrimary)
            .padding(RVSpacing.xl)
        }
    }
}
