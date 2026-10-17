import SwiftUI

enum AppTab: Hashable {
    case feed
    case garage
    case repair
    case shop
    case profile
}

/// Navigationsweiche: zuerst die Simson-Splash-Animation, dann je nach Anmeldestatus Login oder
/// die Haupt-TabView (Feed, Garage, Reparatur, Shop, Profil).
struct RootView: View {
    @EnvironmentObject var auth: AuthViewModel
    @State private var splashFinished = false
    @State private var selectedTab: AppTab = .feed

    var body: some View {
        ZStack {
            if !splashFinished {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.3)) { splashFinished = true }
                }
                .transition(.opacity)
            } else if auth.isCheckingSession {
                ZStack {
                    AppColor.backgroundDark.ignoresSafeArea()
                    ProgressView().tint(AppColor.volt)
                }
            } else if auth.currentUser != nil {
                mainTabs
            } else {
                LoginView()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var mainTabs: some View {
        TabView(selection: $selectedTab) {
            FeedView(onOpenOwnProfile: { selectedTab = .profile })
                .tabItem { Label("Feed", systemImage: "play.rectangle.fill") }
                .tag(AppTab.feed)
            GarageView()
                .tabItem { Label("Garage", systemImage: "wrench.and.screwdriver.fill") }
                .tag(AppTab.garage)
            RepairView()
                .tabItem { Label("Reparatur", systemImage: "gearshape.fill") }
                .tag(AppTab.repair)
            ShopView()
                .tabItem { Label("Shop", systemImage: "cart.fill") }
                .tag(AppTab.shop)
            ProfileView()
                .tabItem { Label("Profil", systemImage: "person.circle.fill") }
                .tag(AppTab.profile)
        }
        .tint(AppColor.volt)
    }
}
