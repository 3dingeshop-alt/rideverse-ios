import SwiftUI

/// V14: Schnellzugriffe im eigenen Profil wie bei TikTok. Spiegel zu Android `ProfileQuickLinks`.
struct ProfileQuickLinks: View {
    let user: User
    let onWorkshop: () -> Void
    @ObservedObject private var router = ProfileRouter.shared
    @State private var showZweitakt = false

    /// Zweitaktkalender nur für Nutzer mit einer Klassiker-Marke (wie bisher der eigene Tab).
    private var showsZweitakt: Bool { user.vehicleCategories.contains(where: VehicleCategory.classicGroup.contains) }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button(action: onWorkshop) { chip("wrench.and.screwdriver", featureText("Werkstatt", "Workshop")) }
                if showsZweitakt {
                    Button { showZweitakt = true } label: { chip("calendar", "Zweitakt") }
                }
                NavigationLink { ClubsView() } label: { chip("person.3", "Clubs") }
                NavigationLink { DealsView() } label: { chip("gift", "Deals") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, RVSpacing.l)
        }
        .padding(.bottom, RVSpacing.m)
        // Der Kalender bringt seinen eigenen Navigationsstapel mit und öffnet deshalb als Blatt (Wischen nach unten schließt).
        .sheet(isPresented: $showZweitakt) { ZweitaktView() }
        .onAppear { consumeRequest() }
        .onChange(of: router.pendingZweitakt) { _ in consumeRequest() }
        .onChange(of: router.rootRequest) { _ in showZweitakt = false }
    }

    private func consumeRequest() {
        guard router.pendingZweitakt else { return }
        router.pendingZweitakt = false
        if showsZweitakt { showZweitakt = true }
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
