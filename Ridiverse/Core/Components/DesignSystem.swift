import SwiftUI

/// Rideverse-Designsystem: feste Abstände, Radien und wiederverwendbare Bausteine.
/// Android spiegelt dieselben Werte in `core/theme/Dimens.kt` und `core/ui/components/DesignSystem.kt`.
enum RVSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
}

/// V2-Radien: Chips/Symbolkacheln s, Eingabefelder m, Karten/Buttons l, Sheets/Hero xl (wie Android `RVRadius`).
enum RVRadius {
    static let s: CGFloat = 10
    static let m: CGFloat = 14
    static let l: CGFloat = 20
    static let xl: CGFloat = 28
}

/// Federndes Drücken (97 %) für Buttons, Chips und Zeilen – wie Android `rvClickable`.
struct RVPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(RVMotion.press, value: configuration.isPressed)
    }
}

/// Kompaktes Suchfeld (36 pt hoch) statt großer grauer Flächen.
struct RVSearchField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: "magnifyingglass").font(.subheadline).foregroundColor(AppColor.textSecondary)
            TextField(placeholder, text: $text)
                .font(.subheadline)
                .foregroundColor(AppColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary) }
                    .accessibilityLabel(featureText("Suche leeren", "Clear search"))
            }
        }
        .padding(.horizontal, RVSpacing.m)
        .frame(height: 36)
        .background(AppColor.fieldGlass, in: Capsule())
        .overlay(Capsule().stroke(AppColor.separator, lineWidth: 0.5))
    }
}

extension AppColor {
    /// Feine, durchscheinende Füllung für Eingabefelder auf Glasflächen (statt dunkler Vollfläche). Android: `rvFieldGlass`.
    static var fieldGlass: Color { textPrimary.opacity(0.07) }
}

/// Durchscheinender Sheet-Hintergrund (Suche, Upload, Kommentare): Inhalt dahinter bleibt weichgezeichnet sichtbar.
/// `presentationBackground` gibt es erst ab iOS 16.4; darunter bleibt der normale Sheet-Hintergrund.
private struct RVGlassSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.ultraThinMaterial).presentationCornerRadius(RVRadius.xl)
        } else {
            content
        }
    }
}

extension View {
    func rvGlassSheet() -> some View { modifier(RVGlassSheet()) }
}

/// Abschnittsüberschrift in Listen und Menüs.
struct RVSectionHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.textSecondary)
            .tracking(0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RVSpacing.l)
            .padding(.top, RVSpacing.l)
            .padding(.bottom, RVSpacing.xs)
    }
}

/// Listenzeile mit Symbol, Titel, optionalem Untertitel und Pfeil – für Menüs und Einstellungen.
struct RVListRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = AppColor.accent
    var showsChevron = true
    var badge: String? = nil

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: RVSpacing.s) {
                    Text(title).font(.body).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    if let badge { RVBadge(text: badge) }
                }
                if let subtitle { Text(subtitle).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(2) }
            }
            Spacer(minLength: RVSpacing.s)
            if showsChevron { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.7)) }
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Kleines Abzeichen (z. B. „Beta“, „Neu“).
struct RVBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).foregroundColor(AppColor.accent)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(AppColor.accent.opacity(0.12), in: Capsule())
    }
}

/// Gruppierte Fläche für Listen (abgerundet, ohne Schatten, mit feinen Trennlinien zwischen den Zeilen).
struct RVGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, lineWidth: 0.5))
            .padding(.horizontal, RVSpacing.l)
    }
}

/// Feine Trennlinie, eingerückt bis zum Text einer `RVListRow`.
struct RVDivider: View {
    var inset: CGFloat = 58
    var body: some View { Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, inset) }
}

extension View {
    /// Karte: Oberfläche, Radius 16, feine Kontur statt großer Schatten.
    func rvCard(padding: CGFloat = RVSpacing.l) -> some View {
        self.padding(padding)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, lineWidth: 0.5))
    }

    /// Durchscheinende Glasfläche für schwebende Leisten und Bedienelemente.
    func rvGlass(cornerRadius: CGFloat = RVRadius.l) -> some View {
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(AppColor.separator, lineWidth: 0.5))
    }
}
