import SwiftUI

/// Sponsor-Link aus den Serverfeldern: nur `https`, mit Host (mit Punkt), ohne Zugangsdaten, höchstens 300 Zeichen.
/// Alles andere wird ignoriert und nie geöffnet.
enum SponsorLink {
    static func url(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, raw.count <= 300, let url = URL(string: raw),
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host, host.contains(".") else { return nil }
        return url
    }
}

/// Pflicht-Kennzeichnung auf Sponsor-Videos: „Gesponsert · Name“ und, wenn vorhanden, ein https-Link im externen Browser.
/// Liegt über Videos und nutzt deshalb die Medienfarben (immer hell auf dunklem Grund).
struct SponsoredLabel: View {
    let sponsorName: String?
    let linkUrl: String?
    /// V3: gesetzt im Feed, damit ein geöffneter Link als Klick für die Sponsoren-Reichweite zählt.
    var shortId: String? = nil
    @Environment(\.openURL) private var openURL

    private var title: String {
        let name = (sponsorName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = featureText("Gesponsert", "Sponsored")
        return name.isEmpty ? base : base + " · " + name
    }

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundColor(AppColor.onMedia)
                .lineLimit(1)
                .truncationMode(.tail)
            if let url = SponsorLink.url(linkUrl) {
                Button {
                    openURL(url)
                    if let shortId { Task { await SponsorReach.shared.click(shortId) } }
                } label: {
                    HStack(spacing: RVSpacing.xs) {
                        Text(featureText("Mehr erfahren", "Learn more"))
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(AppColor.onBrand)
                    .lineLimit(1)
                    .padding(.horizontal, RVSpacing.s)
                    .padding(.vertical, RVSpacing.xs)
                    .background(AppColor.brandGradient, in: Capsule())
                }
            }
        }
        .padding(.horizontal, RVSpacing.m)
        .padding(.vertical, RVSpacing.xs + 2)
        .background(Color.black.opacity(0.55), in: Capsule())
        .overlay(Capsule().stroke(AppColor.onMedia.opacity(0.25), lineWidth: 0.5))
    }
}

/// Kleine, klare Kennzeichnung für Listen (Showcase): Text im Theme, ohne Videofläche.
struct SponsoredTag: View {
    var body: some View {
        Text(featureText("Gesponsert", "Sponsored"))
            .font(.caption2.weight(.bold))
            .foregroundColor(AppColor.onBrand)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, RVSpacing.s)
            .padding(.vertical, RVSpacing.xs / 2)
            .background(AppColor.brandGradient, in: Capsule())
    }
}
