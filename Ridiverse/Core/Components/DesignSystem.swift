import SwiftUI

/// RideVerse-Designsystem V15 „Cockpit“: feste Abstände, Radien und wiederverwendbare Bausteine.
/// Sprache: getönte Flächen der Farbwelt, breite Schrift für Titel und Zahlen (`RVType`), Farbe nur als Akzent; kompakte Listen.
enum RVSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
}

/// V3-Radien: Symbolkacheln s, Eingabefelder/Gruppen m, Karten l, Sheets/Hero xl.
enum RVRadius {
    static let s: CGFloat = 8
    static let m: CGFloat = 14
    static let l: CGFloat = 18
    static let xl: CGFloat = 26
}

/// Federndes Drücken (97 %) für Buttons, Chips und Zeilen. Die ganze Fläche des Knopfs reagiert: Lücken zwischen Symbol und Text
/// gehören dazu, und ein randfüllendes Bild fängt keine Tipps außerhalb des Knopfs ab (`.clipped()` begrenzt nur die Anzeige).
struct RVPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(RVMotion.press, value: configuration.isPressed)
    }
}

/// Kompaktes Suchfeld (38 pt) wie in WhatsApp/iOS.
struct RVSearchField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Image(systemName: "magnifyingglass").font(.subheadline.weight(.medium)).foregroundColor(AppColor.textSecondary)
            TextField(placeholder, text: $text)
                .font(.body)
                .foregroundColor(AppColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary)
                        .frame(width: 32, height: 38).contentShape(Rectangle())
                }
                    .accessibilityLabel(featureText("Suche leeren", "Clear search"))
            }
        }
        .padding(.horizontal, RVSpacing.m)
        .frame(height: 38)
        .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.m - 2, style: .continuous))
    }
}

extension AppColor {
    /// Füllung für Eingabefelder (V3: ruhige graue Fläche statt Kontur).
    static var fieldGlass: Color { surfaceRaised.opacity(0.9) }
}

/// Sheet-Hintergrund (Suche, Upload, Kommentare): V3 mit Weichzeichnung und großem Radius.
private struct RVGlassSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.regularMaterial).presentationCornerRadius(RVRadius.xl)
        } else {
            content
        }
    }
}

extension View {
    func rvGlassSheet() -> some View { modifier(RVGlassSheet()) }
}

/// Abschnittsüberschrift über einer Gruppe – V15: breite Schrift mit kurzem Akzentstrich davor.
struct RVSectionHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Capsule().fill(AppColor.accent).frame(width: 3, height: RVSpacing.m)
            Text(title)
                .font(RVType.section)
                .foregroundColor(AppColor.textPrimary)
        }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RVSpacing.l + RVSpacing.xs)
            .padding(.top, RVSpacing.xl)
            .padding(.bottom, RVSpacing.s - 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Symbol-Kachel – V15: farbiges Symbol auf zart getönter Fläche derselben Farbe (ruhiger als satte Kacheln).
/// Ohne vorgegebene Farbe wählt sie eine feste Farbe passend zum Symbol (gleiches Symbol = gleiche Farbe).
struct RVIconTile: View {
    let icon: String
    var tint: Color? = nil
    var size: CGFloat = 30

    static let colors: [Color] = [
        Color(hex: 0x0A84FF), Color(hex: 0x30D158), Color(hex: 0xFF9F0A), Color(hex: 0xFF453A),
        Color(hex: 0xBF5AF2), Color(hex: 0x40C8E0), Color(hex: 0xFF375F), Color(hex: 0x5E5CE6),
    ]

    static func color(for icon: String) -> Color {
        let sum = icon.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFFFFFF }
        return colors[sum % colors.count]
    }

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundColor(tint ?? Self.color(for: icon))
            .frame(width: size, height: size)
            .background((tint ?? Self.color(for: icon)).opacity(0.18), in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
    }
}

/// Listenzeile mit Symbol-Kachel, Titel, optionalem Untertitel und Pfeil – für Menüs und Einstellungen.
struct RVListRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    /// Ohne Angabe bekommt die Kachel eine feste Farbe zum Symbol (V3); mit Angabe genau diese Farbe.
    var tint: Color? = nil
    var showsChevron = true
    var badge: String? = nil

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            RVIconTile(icon: icon, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: RVSpacing.s) {
                    Text(title).font(.body).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    if let badge { RVBadge(text: badge) }
                }
                if let subtitle { Text(subtitle).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(2) }
            }
            Spacer(minLength: RVSpacing.s)
            if showsChevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.6)) }
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Kleines Abzeichen (z. B. „Neu“, Zähler).
struct RVBadge: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2.weight(.bold)).foregroundColor(AppColor.onBrand)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(AppColor.pulse, in: Capsule())
    }
}

/// Gruppierte Fläche für Listen (getönt, abgerundet, hauchfeine Kante, ohne Schatten, mit feinen Trennlinien zwischen den Zeilen).
struct RVGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5).allowsHitTesting(false))
            .padding(.horizontal, RVSpacing.l)
            .rvAppear()
    }
}

/// Feine Trennlinie, eingerückt bis zum Text einer `RVListRow` (16 + 30 + 12).
struct RVDivider: View {
    var inset: CGFloat = 58
    var body: some View { Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, inset) }
}

/// Großer Seitentitel mit optionalen Aktionen rechts (wie WhatsApp „Chats“ oder TikTok-Profil).
struct RVLargeTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: RVSpacing.m) {
            Text(title).font(RVType.display).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: RVSpacing.s)
            trailing
        }
        .padding(.horizontal, RVSpacing.l + RVSpacing.xs)
        .padding(.top, RVSpacing.s)
        .padding(.bottom, RVSpacing.xs)
    }
}

extension RVLargeTitle where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

/// Runder Symbol-Button für Kopfzeilen (38 pt, ruhige Fläche).
struct RVIconButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)
                .frame(width: 38, height: 38)
                .background(AppColor.surfaceRaised, in: Circle())
        }
        .buttonStyle(RVPressStyle(scale: 0.9))
        .accessibilityLabel(Text(label))
    }
}

/// Filter-Pillen in einer waagrechten Reihe (WhatsApp: Alle · Ungelesen · Gruppen).
struct RVFilterBar<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(options.indices, id: \.self) { index in
                    let option = options[index]
                    let selected = option.0 == selection
                    Button {
                        withAnimation(RVMotion.settle) { selection = option.0 }
                    } label: {
                        Text(option.1)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundColor(selected ? AppColor.onBrand : AppColor.textPrimary)
                            .padding(.horizontal, RVSpacing.m + 2)
                            .padding(.vertical, 7)
                            .background(selected ? AppColor.pulse : AppColor.surfaceRaised, in: Capsule())
                    }
                    .buttonStyle(RVPressStyle(scale: 0.94))
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }
}

/// Kennzahl mit Beschriftung (Profil: Folge ich · Follower · Likes; Garage: Kilometer). In einer `RVStatStrip` gleich breit.
struct RVStat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(RVType.number).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.55)
            Text(label).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(minWidth: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Zahlenleiste über die volle Breite, oben und unten mit feiner Linie. Jede Zahl darin mit `.frame(maxWidth: .infinity)` gleich breit machen.
struct RVStatStrip<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(alignment: .top, spacing: 0) { content }
            .padding(.vertical, RVSpacing.m)
            .overlay(alignment: .top) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }
}

extension View {
    /// Karte: satte Fläche, Radius l, ohne Schatten.
    func rvCard(padding: CGFloat = RVSpacing.l) -> some View {
        self.padding(padding).rvGlass(cornerRadius: RVRadius.l)
    }

    /// V3: Karten- bzw. Leistenfläche (siehe `RVGlassModifier`).
    func rvGlass(cornerRadius: CGFloat = RVRadius.l) -> some View {
        modifier(RVGlassModifier(radius: cornerRadius))
    }
}
