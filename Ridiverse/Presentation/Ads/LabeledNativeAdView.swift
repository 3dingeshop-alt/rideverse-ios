import SwiftUI
import GoogleMobileAds

/// Gemeinsame Teile aller nativen Anzeigen: Kennzeichen „Anzeige“, Googles Pflichtzeichen, Texte und Knopf.
/// Google verlangt für native Anzeigen seine eigene Ansicht; nur so zählen Einblendungen und Tipps.
class LabeledNativeAdView: GADNativeAdView {
    let icon = UIImageView()
    let headline = UILabel()
    let bodyLabel = UILabel()
    let action = UIButton(type: .system)
    /// Kennzeichen, Werbender und Googles Dreieck in einer Zeile.
    let topRow = UIStackView()
    private let badge = PaddedLabel()
    private let advertiserLabel = UILabel()
    /// Eigener Platz für Googles Pflichtzeichen (Dreieck), sonst setzt das SDK es winzig irgendwohin.
    private let choices = GADAdChoicesView()
    private static let choicesSize: CGFloat = 24
    private static let minTapSize: CGFloat = 44

    init(textColor: UIColor, mutedColor: UIColor) {
        super.init(frame: .zero)
        badge.text = featureText("Anzeige", "Ad")
        badge.font = .preferredFont(forTextStyle: .caption1)
        badge.textColor = textColor
        badge.backgroundColor = textColor.withAlphaComponent(0.2)
        badge.layer.cornerRadius = RVRadius.s
        badge.clipsToBounds = true
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        advertiserLabel.font = .preferredFont(forTextStyle: .caption1)
        advertiserLabel.textColor = mutedColor
        advertiserLabel.setContentHuggingPriority(.init(1), for: .horizontal)

        icon.contentMode = .scaleAspectFill
        icon.layer.cornerRadius = RVRadius.s
        icon.clipsToBounds = true
        headline.textColor = textColor
        bodyLabel.textColor = mutedColor

        var style = UIButton.Configuration.filled()
        style.baseBackgroundColor = UIColor(AppColor.pulse)
        style.baseForegroundColor = UIColor(AppColor.onBrand)
        style.cornerStyle = .capsule
        style.contentInsets = .init(top: RVSpacing.m, leading: RVSpacing.l, bottom: RVSpacing.m, trailing: RVSpacing.l)
        action.configuration = style
        // Den Tipp wertet Google über die ganze Ansicht aus, nicht der Knopf selbst.
        action.isUserInteractionEnabled = false

        [badge, advertiserLabel, choices].forEach { topRow.addArrangedSubview($0) }
        topRow.spacing = RVSpacing.s
        topRow.alignment = .center
        NSLayoutConstraint.activate([
            topRow.heightAnchor.constraint(greaterThanOrEqualToConstant: RVSpacing.xxl),
            choices.widthAnchor.constraint(equalToConstant: Self.choicesSize),
            choices.heightAnchor.constraint(equalToConstant: Self.choicesSize),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }

    /// Erst aufrufen, wenn alle Teile in der Ansicht liegen.
    func connect() {
        headlineView = headline
        bodyView = bodyLabel
        advertiserView = advertiserLabel
        iconView = icon
        callToActionView = action
        adChoicesView = choices
    }

    func show(_ ad: GADNativeAd) {
        guard nativeAd !== ad else { return }
        ad.rootViewController = AdService.topViewController()
        mediaView?.mediaContent = ad.mediaContent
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

    /// Das Dreieck ist klein: Tipps knapp daneben zählen auch dafür, nicht für die Anzeige.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let extra = (Self.minTapSize - Self.choicesSize) / 2
        if choices.convert(choices.bounds, to: self).insetBy(dx: -extra, dy: -extra).contains(point),
           let target = choices.hitTest(CGPoint(x: choices.bounds.midX, y: choices.bounds.midY), with: event) { return target }
        return super.hitTest(point, with: event)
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
