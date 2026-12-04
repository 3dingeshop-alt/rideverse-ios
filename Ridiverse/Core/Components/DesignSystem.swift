import SwiftUI

/// RideVerse-Designsystem V3: feste Abstände, Radien und wiederverwendbare Bausteine.
/// Sprache: Medien zuerst, ruhige neutrale Flächen, Farbe nur als Akzent; Listen wie iOS-/WhatsApp-Einstellungen.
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

/// Federndes Drücken (97 %) für Buttons, Chips und Zeilen.
struct RVPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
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
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary) }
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

/// Abschnittsüberschrift über einer Gruppe – V3: ruhig, nicht in Großbuchstaben (wie WhatsApp).
struct RVSectionHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: RVSpacing.s) {
            Capsule().fill(AppColor.brandGradient).frame(width: 18, height: 4)
            Text(title.uppercased())
                .font(.caption.weight(.heavy)).tracking(1.1)
                .foregroundColor(AppColor.textSecondary)
        }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RVSpacing.l + RVSpacing.xs)
            .padding(.top, RVSpacing.xl)
            .padding(.bottom, RVSpacing.s - 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Farbige Symbol-Kachel wie in den iOS-Einstellungen: weißes Symbol auf satter Farbe.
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
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [(tint ?? Self.color(for: icon)), (tint ?? Self.color(for: icon)).opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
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

/// Gruppierte Fläche für Listen (satt, abgerundet, ohne Schatten, mit feinen Trennlinien zwischen den Zeilen).
struct RVGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.edgeGradient, lineWidth: 1))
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
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(title).font(.largeTitle.weight(.black)).italic().foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                Capsule().fill(AppColor.brandGradient).frame(width: 46, height: 5)
            }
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
                .overlay(Circle().stroke(AppColor.edgeGradient, lineWidth: 1))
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
                            .background(selected ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceRaised), in: Capsule())
                            .shadow(color: selected ? AppColor.pulse.opacity(0.35) : .clear, radius: 8)
                    }
                    .buttonStyle(RVPressStyle(scale: 0.94))
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }
}

/// Zahl mit Beschriftung (Profil: Folge ich · Follower · Likes).
struct RVStat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.black)).foregroundColor(AppColor.textPrimary).monospacedDigit()
            Text(label.uppercased()).font(.caption2.weight(.bold)).tracking(0.8).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(minWidth: 64)
        .accessibilityElement(children: .combine)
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

extension View {
    /// Leuchtender Ring um Profilbilder.
    func rvStoryRing() -> some View {
        padding(4).overlay(Circle().stroke(AngularGradient(colors: [AppColor.pulse, AppColor.pulseEnd, AppColor.pulse], center: .center), lineWidth: 3))
            .shadow(color: AppColor.pulse.opacity(0.35), radius: 14)
    }

    /// „Cockpit“-Karte für die Profilzahlen.
    func rvStatCard() -> some View {
        padding(.vertical, RVSpacing.m).frame(maxWidth: .infinity)
            .background(AppColor.surfaceElevated.opacity(0.85), in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.edgeGradient, lineWidth: 1))
            .padding(.horizontal, RVSpacing.l)
    }
}
