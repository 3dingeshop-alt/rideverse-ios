import SwiftUI

/// V14: Schnellzugriffe im eigenen Profil wie bei TikTok. Spiegel zu Android `ProfileQuickLinks`.
struct ProfileQuickLinks: View {
    let user: User
    let onWorkshop: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button(action: onWorkshop) { chip("wrench.and.screwdriver", featureText("Werkstatt", "Workshop")) }
                NavigationLink { ClubsView() } label: { chip("person.3", "Clubs") }
                NavigationLink { ColorWorldView() } label: { chip("paintpalette", featureText("Farbwelt", "Colors")) }
                NavigationLink { DealsView() } label: { chip("gift", "Deals") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, RVSpacing.l)
        }
        .padding(.bottom, RVSpacing.m)
    }

    private func chip(_ icon: String, _ title: String) -> some View {
        HStack(spacing: RVSpacing.xs) {
            Image(systemName: icon).font(.footnote)
            Text(title).font(.footnote).lineLimit(1)
        }
        .foregroundColor(AppColor.textPrimary)
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
        .background(AppColor.surfaceElevated, in: Capsule())
    }
}
