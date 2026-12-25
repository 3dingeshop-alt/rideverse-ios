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

/// Google verlangt für native Anzeigen seine eigene Ansicht; nur so zählen Einblendungen und Tipps.
private struct NativeAdCard: UIViewRepresentable {
    let ad: GADNativeAd

    func makeUIView(context: Context) -> NativeAdCardView { NativeAdCardView() }
    func updateUIView(_ view: NativeAdCardView, context: Context) { view.show(ad) }
    static func dismantleUIView(_ view: NativeAdCardView, coordinator: ()) { view.nativeAd = nil }
}

private final class NativeAdCardView: GADNativeAdView {
    private let badge = PaddedLabel()
    private let advertiserLabel = UILabel()
    private let media = GADMediaView()
    private let icon = UIImageView()
    private let headline = UILabel()
    private let bodyLabel = UILabel()
    private let action = UIButton(type: .system)
    /// Eigener Platz für Googles Pflichtzeichen (Dreieck), sonst setzt das SDK es winzig direkt unter die Kopfleiste.
    private let choices = GADAdChoicesView()
    private static let choicesSize: CGFloat = 24
    private static let minTapSize: CGFloat = 44

    init() {
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }

    /// Das Dreieck ist klein: Tipps knapp daneben zählen auch dafür, nicht für die Anzeige.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let extra = (Self.minTapSize - Self.choicesSize) / 2
        if choices.convert(choices.bounds, to: self).insetBy(dx: -extra, dy: -extra).contains(point),
           let target = choices.hitTest(CGPoint(x: choices.bounds.midX, y: choices.bounds.midY), with: event) { return target }
        return super.hitTest(point, with: event)
    }

    func show(_ ad: GADNativeAd) {
        guard nativeAd !== ad else { return }
        ad.rootViewController = AdService.topViewController()
        media.mediaContent = ad.mediaContent
        headline.text = ad.headline
        bodyLabel.text = ad.body
        bodyLabel.isHidden = (ad.body ?? "").isEmpty
        advertiserLabel.text = ad.advertiser
        icon.image = ad.icon?.image
        icon.isHidden = ad.icon?.image == nil
        action.configuration?.title = ad.callToAction
        action.isHidden = (ad.callToAction ?? "").isEmpty
        // Zuletzt setzen: Ab hier verknüpft Google die Ansichten mit der Anzeige.
        nativeAd = ad
    }

    private func build() {
        badge.text = featureText("Anzeige", "Ad")
        badge.font = .preferredFont(forTextStyle: .caption1)
        badge.textColor = UIColor(AppColor.onMedia)
        badge.backgroundColor = UIColor(AppColor.onMedia.opacity(0.2))
        badge.layer.cornerRadius = RVRadius.s
        badge.clipsToBounds = true
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        advertiserLabel.font = .preferredFont(forTextStyle: .caption1)
        advertiserLabel.textColor = UIColor(AppColor.onMediaMuted)

        media.contentMode = .scaleAspectFit
        media.setContentHuggingPriority(.defaultLow, for: .vertical)
        media.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        icon.contentMode = .scaleAspectFill
        icon.layer.cornerRadius = RVRadius.s
        icon.clipsToBounds = true

        headline.font = .preferredFont(forTextStyle: .headline)
        headline.textColor = UIColor(AppColor.onMedia)
        headline.numberOfLines = 2

        bodyLabel.font = .preferredFont(forTextStyle: .subheadline)
        bodyLabel.textColor = UIColor(AppColor.onMediaMuted)
        bodyLabel.numberOfLines = 3

        var style = UIButton.Configuration.filled()
        style.baseBackgroundColor = UIColor(AppColor.pulse)
        style.baseForegroundColor = UIColor(AppColor.onBrand)
        style.cornerStyle = .capsule
        style.contentInsets = .init(top: RVSpacing.m, leading: RVSpacing.l, bottom: RVSpacing.m, trailing: RVSpacing.l)
        action.configuration = style
        // Den Tipp wertet Google über die ganze Ansicht aus, nicht der Knopf selbst.
        action.isUserInteractionEnabled = false

        advertiserLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        let top = UIStackView(arrangedSubviews: [badge, advertiserLabel, choices])
        top.spacing = RVSpacing.s
        top.alignment = .center

        let title = UIStackView(arrangedSubviews: [icon, headline])
        title.spacing = RVSpacing.m
        title.alignment = .center

        let column = UIStackView(arrangedSubviews: [top, media, title, bodyLabel, action])
        column.axis = .vertical
        column.spacing = RVSpacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            top.heightAnchor.constraint(greaterThanOrEqualToConstant: RVSpacing.xxl),
            choices.widthAnchor.constraint(equalToConstant: Self.choicesSize),
            choices.heightAnchor.constraint(equalToConstant: Self.choicesSize),
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 44),
            // Unter 120 pt liefert Google keine Videoanzeigen aus.
            media.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])

        mediaView = media
        headlineView = headline
        bodyView = bodyLabel
        advertiserView = advertiserLabel
        iconView = icon
        callToActionView = action
        adChoicesView = choices
    }
}

/// Text mit Innenabstand für das Kennzeichen „Anzeige“.
private final class PaddedLabel: UILabel {
    private let inset = UIEdgeInsets(top: RVSpacing.xs, left: RVSpacing.s, bottom: RVSpacing.xs, right: RVSpacing.s)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: inset)) }
    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + inset.left + inset.right, height: size.height + inset.top + inset.bottom)
    }
}
