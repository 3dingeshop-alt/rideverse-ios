import SwiftUI

/// V15: kurze Auswertung im eigenen Profil – alle Aufrufe zusammen, das meistgesehene Video (Tippen öffnet es) und kleine
/// Balken der letzten Videos. Nutzt nur die schon geladenen Videos, keine zusätzliche Abfrage. Ohne Aufrufe unsichtbar.
struct ProfileInsightsRow: View {
    let videos: [ShortVideo]

    private var ready: [ShortVideo] { videos.filter { $0.processingStatus == "ready" } }
    private var best: ShortVideo? { ready.filter { $0.viewCount > 0 }.max { $0.viewCount < $1.viewCount } }
    private var totalViews: Int64 { videos.reduce(0) { $0 + $1.viewCount } }
    /// Die letzten acht Videos, ältestes links.
    private var recent: [ShortVideo] { Array(ready.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }.prefix(8).reversed()) }

    var body: some View {
        if let best {
            NavigationLink { ContentDestinationView(item: .video(best)) } label: {
                HStack(spacing: RVSpacing.m) {
                    RVIconTile(icon: "chart.bar.fill", tint: AppColor.accent, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("\(totalViews.formatted(.number.locale(rvLocale))) Aufrufe insgesamt", "\(totalViews.formatted(.number.locale(rvLocale))) views in total"))
                            .font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Text(featureText("Meistgesehen: ", "Most viewed: ") + bestTitle(best) + " · \(best.viewCount.formatted(.number.locale(rvLocale)))")
                            .font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: RVSpacing.s)
                    if recent.count > 1 { bars(bestId: best.id) }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.6))
                }
                .padding(RVSpacing.m)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5))
                .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle())
            .padding(.horizontal, RVSpacing.l)
            .padding(.bottom, RVSpacing.m)
        }
    }

    private func bars(bestId: String) -> some View {
        let list = recent
        let top = max(1, list.map(\.viewCount).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(list, id: \.id) { video in
                let share = CGFloat(video.viewCount) / CGFloat(top)
                Capsule()
                    .fill(video.id == bestId ? AppColor.accent : AppColor.accent.opacity(0.4))
                    .frame(width: RVSpacing.xs, height: max(RVSpacing.xs, RVSpacing.xxl * share))
            }
        }
        .frame(height: RVSpacing.xxl, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func bestTitle(_ video: ShortVideo) -> String {
        let caption = video.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return caption.isEmpty ? featureText("Video ohne Titel", "Untitled video") : String(caption.prefix(40))
    }
}
