import SwiftUI
import FirebaseRemoteConfig

/// ☰-Menü: freiwillig ein Werbevideo ansehen und dafür 24 Stunden keine Anzeigen im Feed und in Listen sehen.
/// Das Video beim Wechsel der Profil-Animation bleibt davon unberührt. Schalter in Remote Config: `ad_free_enabled`.
struct AdFreeRow: View {
    let user: User
    let onMessage: (String) -> Void
    @State private var until: Date?
    @State private var asking = false
    @State private var watching = false

    /// Nur für Konten, die sonst auch Anzeigen sehen würden.
    @MainActor static func isOffered(for user: User) -> Bool {
        guard FeatureSwitch.listAds else { return false }
        if user.role == .admin { return true }
        guard AdConfig.isValid(AdConfig.rewardedAdFreeID), RemoteConfig.remoteConfig()["ad_free_enabled"].boolValue else { return false }
        return FeedAdCoordinator.isOffered(for: user) || InlineAdPlace.allCases.contains { InlineAdStore.isOffered($0, for: user) }
    }

    var body: some View {
        Button { asking = true } label: {
            RVListRow(icon: "play.rectangle", title: featureText("24 Stunden ohne Werbung", "24 hours without ads"),
                      subtitle: subtitle, showsChevron: until == nil)
        }
        .buttonStyle(.plain)
        .disabled(until != nil || watching)
        .overlay(alignment: .trailing) { if watching { ProgressView().tint(AppColor.accent).padding(.trailing, RVSpacing.l) } }
        .onAppear { until = AdFreePass.until(user.uid) }
        .confirmationDialog(featureText("24 Stunden ohne Werbung", "24 hours without ads"), isPresented: $asking, titleVisibility: .visible) {
            Button(featureText("Werbevideo ansehen", "Watch video ad")) { Task { await watch() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Nach einem kurzen Werbevideo siehst du 24 Stunden keine Anzeigen im Feed und in Listen. Beim Wechsel der Profil-Animation kommt weiterhin ein Video.",
                             "After one short video ad you see no ads in the feed or in lists for 24 hours. Changing your profile animation still plays a video."))
        }
    }

    private var subtitle: String {
        guard let until else { return featureText("Einmal ein kurzes Werbevideo ansehen", "Watch one short video ad") }
        return featureText("Aktiv bis ", "Active until ") + until.formatted(.dateTime.weekday(.wide).hour().minute())
    }

    @MainActor private func watch() async {
        guard !watching else { return }
        watching = true
        defer { watching = false }
        switch await EffectAdGate.watch(user: user, unitID: AdConfig.rewardedAdFreeID) {
        case .watched:
            AdFreePass.start(user.uid)
            until = AdFreePass.until(user.uid)
        case .cancelled: break
        case .unavailable:
            onMessage(featureText("Gerade ist kein Werbevideo da. Versuch es später noch einmal.", "No video ad is available right now. Please try again later."))
        }
    }
}
