import SwiftUI
import GoogleMobileAds

/// Anzeige als eigene Seite im Videofeed: gekennzeichnet, stumm, ohne Herz und Kommentare. Liegt frei zwischen Kopf- und
/// Tab-Leiste, damit nichts von der App Googles Pflichtzeichen oder den Knopf verdeckt.
struct FeedAdPage: View {
    let ad: GADNativeAd
    let isActive: Bool
    let topInset: CGFloat
    let bottomInset: CGFloat
    let autoAdvance: Bool
    let onEnded: () -> Void

    private static let advanceSeconds: UInt64 = 7

    var body: some View {
        ZStack {
            Color.black
            NativeAdCard(ad: ad)
                .padding(.horizontal, RVSpacing.l)
                .padding(.top, topInset + RVSpacing.xxl)
                .padding(.bottom, bottomInset + RVSpacing.l)
        }
        .task(id: isActive && autoAdvance) {
            guard isActive, autoAdvance else { return }
            try? await Task.sleep(nanoseconds: Self.advanceSeconds * 1_000_000_000)
            if !Task.isCancelled { onEnded() }
        }
    }
}

private struct NativeAdCard: UIViewRepresentable {
    let ad: GADNativeAd

    func makeUIView(context: Context) -> NativeAdCardView { NativeAdCardView() }
    func updateUIView(_ view: NativeAdCardView, context: Context) { view.show(ad) }
    static func dismantleUIView(_ view: NativeAdCardView, coordinator: ()) { view.nativeAd = nil }
}

private final class NativeAdCardView: LabeledNativeAdView {
    init() {
        super.init(textColor: UIColor(AppColor.onMedia), mutedColor: UIColor(AppColor.onMediaMuted))
        let media = GADMediaView()
        media.contentMode = .scaleAspectFit
        media.setContentHuggingPriority(.defaultLow, for: .vertical)
        media.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        headline.font = .preferredFont(forTextStyle: .headline)
        headline.numberOfLines = 2
        bodyLabel.font = .preferredFont(forTextStyle: .subheadline)
        bodyLabel.numberOfLines = 3

        let title = UIStackView(arrangedSubviews: [icon, headline])
        title.spacing = RVSpacing.m
        title.alignment = .center
        let column = UIStackView(arrangedSubviews: [topRow, media, title, bodyLabel, action])
        column.axis = .vertical
        column.spacing = RVSpacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
            // Unter 120 pt liefert Google keine Videoanzeigen aus.
            media.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
        mediaView = media
        connect()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }
}
