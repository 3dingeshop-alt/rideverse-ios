import SwiftUI

/// V14: Schnellzugriffe im eigenen Profil wie bei TikTok. Spiegel zu Android `ProfileQuickLinks`.
struct ProfileQuickLinks: View {
    let user: User
    let onWorkshop: () -> Void

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Button(action: onWorkshop) { tile("wrench.and.screwdriver.fill", featureText("Werkstatt", "Workshop")) }
            NavigationLink { PlusStatusView(user: user) } label: { tile("sparkles", "Plus") }
            NavigationLink { DealsView() } label: { tile("gift.fill", "Deals") }
            NavigationLink { InviteFriendsView() } label: { tile("person.fill.badge.plus", featureText("Einladen", "Invite")) }
        }
        .buttonStyle(RVPressStyle(scale: 0.94))
        .padding(.horizontal, RVSpacing.l)
        .padding(.bottom, RVSpacing.m)
    }

    private func tile(_ icon: String, _ title: String) -> some View {
        VStack(spacing: RVSpacing.s) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundColor(AppColor.onBrand)
                .frame(width: 40, height: 40)
                .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            Text(title).font(.caption.weight(.bold)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RVSpacing.m)
        .rvGlass(cornerRadius: RVRadius.l)
    }
}
