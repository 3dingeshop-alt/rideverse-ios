import SwiftUI
import GoogleMobileAds

/// Gekennzeichnete Anzeige im Stil einer Listenzeile: Symbol, Titel, Text und Knopf; zwischen Beiträgen zusätzlich mit großem Bild.
struct InlineAdCard: UIViewRepresentable {
    let ad: GADNativeAd
    var showsMedia = false

    func makeUIView(context: Context) -> InlineAdCardView { InlineAdCardView(showsMedia: showsMedia) }
    func updateUIView(_ view: InlineAdCardView, context: Context) { view.show(ad) }
    static func dismantleUIView(_ view: InlineAdCardView, coordinator: ()) { view.nativeAd = nil }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: InlineAdCardView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let size = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                  withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: size.height)
    }
}

final class InlineAdCardView: LabeledNativeAdView {
    private static let iconSize: CGFloat = 48

    /// Breite zu Höhe des großen Bildes; hohe Bilder stehen mittig darin.
    private static let mediaRatio: CGFloat = 16 / 9

    init(showsMedia: Bool) {
        super.init(textColor: UIColor(AppColor.textPrimary), mutedColor: UIColor(AppColor.textSecondary))
        backgroundColor = UIColor(AppColor.surface)
        layer.cornerRadius = RVRadius.l
        layer.cornerCurve = .continuous
        clipsToBounds = true
        headline.font = .preferredFont(forTextStyle: .subheadline)
        headline.numberOfLines = 2
        bodyLabel.font = .preferredFont(forTextStyle: .footnote)
        bodyLabel.numberOfLines = 2

        let texts = UIStackView(arrangedSubviews: [headline, bodyLabel])
        texts.axis = .vertical
        texts.spacing = RVSpacing.xs
        let content = UIStackView(arrangedSubviews: [icon, texts])
        content.spacing = RVSpacing.m
        content.alignment = .center
        let column = UIStackView(arrangedSubviews: [topRow, content, action])
        column.axis = .vertical
        column.spacing = RVSpacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: RVSpacing.l),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -RVSpacing.l),
            column.topAnchor.constraint(equalTo: topAnchor, constant: RVSpacing.m),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -RVSpacing.l),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
        ])
        if showsMedia {
            let media = GADMediaView()
            media.contentMode = .scaleAspectFit
            media.layer.cornerRadius = RVRadius.s
            media.clipsToBounds = true
            column.insertArrangedSubview(media, at: 1)
            media.widthAnchor.constraint(equalTo: media.heightAnchor, multiplier: Self.mediaRatio).isActive = true
            mediaView = media
        }
        connect()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }
}
