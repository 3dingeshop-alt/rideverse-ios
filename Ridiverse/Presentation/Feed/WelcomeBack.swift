import SwiftUI

/// Was seit dem letzten Besuch dazukam.
struct WelcomeBack: Equatable {
    /// Erst nach einer echten Pause melden, nicht nach jedem kurzen Wechsel.
    static let minimumPauseMillis: Int64 = 3 * 3_600_000
    let videos: Int
    let posts: Int
    /// Neuestes Video, sonst neuester Beitrag.
    let firstId: String?

    var text: String {
        var parts: [String] = []
        if videos > 0 { parts.append(videos == 1 ? featureText("1 neues Video", "1 new video") : featureText("\(videos) neue Videos", "\(videos) new videos")) }
        if posts > 0 { parts.append(posts == 1 ? featureText("1 neuer Beitrag", "1 new post") : featureText("\(posts) neue Beiträge", "\(posts) new posts")) }
        return parts.joined(separator: " · ")
    }
}

/// Kurze Begrüßung unter der Kopfleiste; verschwindet von selbst, ein Tipp führt zum neuesten Inhalt.
struct WelcomeBackPill: View {
    let news: WelcomeBack
    let onTap: () -> Void
    let onDone: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: RVSpacing.s) {
                Image(systemName: "sparkles").foregroundColor(AppColor.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(featureText("Seit deinem letzten Besuch", "Since your last visit")).font(.caption2).foregroundColor(AppColor.onMediaMuted)
                    Text(news.text).font(.footnote.weight(.bold)).foregroundColor(AppColor.onMedia)
                }
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundColor(AppColor.onMediaMuted)
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppColor.glassBorder, lineWidth: 0.5))
        }
        .buttonStyle(RVPressStyle())
        .environment(\.colorScheme, .dark)
        .task {
            do { try await Task.sleep(nanoseconds: 6_000_000_000) } catch { return }
            onDone()
        }
    }
}
