import SwiftUI

/// V14: Schnellzugriffe im eigenen Profil wie bei TikTok. Spiegel zu Android `ProfileQuickLinks`.
struct ProfileQuickLinks: View {
    let user: User
    let onBanner: () -> Void
    let onWorkshop: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button(action: onWorkshop) { chip("wrench.and.screwdriver", featureText("Werkstatt", "Workshop")) }
                NavigationLink { AvatarEffectPickerView(uid: user.uid, username: user.username, avatarUrl: user.avatarUrl) } label: { chip("wand.and.stars", featureText("Animation", "Animation")) }
                Button(action: onBanner) { chip("photo.on.rectangle.angled", "Banner") }
                NavigationLink { PrivatePostsView(uid: user.uid) } label: { chip("lock", featureText("Nur ich", "Only me")) }
                NavigationLink { ClubsView() } label: { chip("person.3", "Clubs") }
                NavigationLink { WhatsNewView() } label: { chip("sparkles", featureText("Neuerungen", "What's new")) }
                NavigationLink { CostsView() } label: { chip("eurosign.circle", featureText("Kosten", "Costs")) }
                NavigationLink { DeviceTransferView() } label: { chip("iphone.and.arrow.forward", featureText("Handy wechseln", "Switch phone")) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, RVSpacing.l)
        }
        .padding(.bottom, RVSpacing.m)
    }

    private func chip(_ icon: String, _ title: String) -> some View {
        HStack(spacing: RVSpacing.xs) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1)
        }
        .foregroundColor(AppColor.textPrimary)
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
        .background(AppColor.surfaceElevated, in: Capsule())
    }
}
