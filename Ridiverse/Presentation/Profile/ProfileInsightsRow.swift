import SwiftUI

/// V15: kurze Auswertung im eigenen Profil – alle Aufrufe zusammen und das meistgesehene Video (Tippen öffnet es).
/// Nutzt nur die schon geladenen Videos, keine zusätzliche Abfrage. Ohne Aufrufe unsichtbar.
struct ProfileInsightsRow: View {
    let videos: [ShortVideo]

    private var best: ShortVideo? {
        videos.filter { $0.processingStatus == "ready" && $0.viewCount > 0 }.max { $0.viewCount < $1.viewCount }
    }
    private var totalViews: Int64 { videos.reduce(0) { $0 + $1.viewCount } }

    var body: some View {
        if let best {
            NavigationLink { ContentDestinationView(item: .video(best)) } label: {
                RVListRow(
                    icon: "chart.bar.fill",
                    title: featureText("\(totalViews.formatted()) Aufrufe insgesamt", "\(totalViews.formatted()) views in total"),
                    subtitle: featureText("Meistgesehen: ", "Most viewed: ") + bestTitle(best) + " · \(best.viewCount.formatted())",
                    tint: AppColor.accent
                )
            }
            .buttonStyle(.plain)
            .padding(.bottom, RVSpacing.s)
        }
    }

    private func bestTitle(_ video: ShortVideo) -> String {
        let caption = video.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return caption.isEmpty ? featureText("Video ohne Titel", "Untitled video") : String(caption.prefix(40))
    }
}
