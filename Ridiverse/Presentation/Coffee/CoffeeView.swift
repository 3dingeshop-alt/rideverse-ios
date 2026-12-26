import SwiftUI

/// „Kaffee ausgeben“: drei einmalige, beliebig oft wiederholbare Käufe. Freiwillig, kein Abo, keine Gegenleistung.
struct CoffeeView: View {
    @ObservedObject var store: CoffeeStore
    /// Admins sehen vor der Freigabe der Käufe die geplanten Preise und können das Dankeschön ansehen.
    let isAdmin: Bool
    let onPreview: (CoffeeSize) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { store.close() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(RVPressStyle())
                .accessibilityLabel(Text(featureText("Schließen", "Close")))
            }
            .padding(.horizontal, RVSpacing.s)
            ScrollView {
                VStack(spacing: RVSpacing.l) {
                    intro
                    RVGroup {
                        ForEach(CoffeeSize.allCases) { size in
                            row(size)
                            if size != .large { RVDivider(inset: 88) }
                        }
                    }
                    status
                    smallPrint
                    if isAdmin { previewSection }
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(.bottom, RVSpacing.xxxl)
            }
        }
        .background(RVBackdrop().ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }

    private var intro: some View {
        VStack(spacing: RVSpacing.s) {
            Text(featureText("Gib uns einen Kaffee aus", "Buy us a coffee"))
                .font(RVType.display).foregroundColor(AppColor.textPrimary)
            Text(featureText("RideVerse ist kostenlos und ohne Werbung. Wenn dir die App gefällt, hältst du sie damit am Rollen.",
                             "RideVerse is free and has no ads. If you like the app, this keeps it rolling."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, RVSpacing.xxl)
    }

    private func title(_ size: CoffeeSize) -> String {
        switch size {
        case .small: return featureText("Kleiner Kaffee", "Small coffee")
        case .medium: return featureText("Mittlerer Kaffee", "Medium coffee")
        case .large: return featureText("Großer Kaffee", "Large coffee")
        }
    }

    private func detail(_ size: CoffeeSize) -> String {
        switch size {
        case .small: return featureText("Einmal kurz antanken", "A quick top-up")
        case .medium: return featureText("Halber Tank für die Server", "Half a tank for the servers")
        case .large: return featureText("Einmal randvoll", "Filled to the brim")
        }
    }

    private func price(_ size: CoffeeSize) -> String? {
        store.products[size]?.displayPrice ?? (isAdmin ? size.plannedPrice : nil)
    }

    private func row(_ size: CoffeeSize) -> some View {
        Button { Task { await store.buy(size) } } label: {
            HStack(spacing: RVSpacing.m) {
                CoffeeCupIcon(size: size).frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(size)).font(.headline).foregroundColor(AppColor.textPrimary)
                    Text(detail(size)).font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                Spacer(minLength: RVSpacing.s)
                priceTag(size)
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle(scale: 0.97))
        .disabled(store.products[size] == nil || store.buying != nil)
    }

    @ViewBuilder private func priceTag(_ size: CoffeeSize) -> some View {
        if store.buying == size || (store.loadState == .loading && store.products[size] == nil) {
            ProgressView().tint(AppColor.accent)
        } else if let price = price(size) {
            Text(price).font(.headline).foregroundColor(AppColor.onBrand).lineLimit(1)
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                .background(AppColor.pulse, in: Capsule())
                .opacity(store.products[size] == nil ? 0.5 : 1)
        }
    }

    @ViewBuilder private var status: some View {
        if let message = store.message {
            Text(message).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                .multilineTextAlignment(.center).padding(.horizontal, RVSpacing.xxl)
        } else if store.loadState == .unavailable {
            VStack(spacing: RVSpacing.s) {
                Text(featureText("Der Kaffee ist gerade nicht verfügbar.", "Coffee is not available right now."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                Button(featureText("Noch einmal versuchen", "Try again")) { Task { await store.load() } }
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
            }
        }
    }

    private var smallPrint: some View {
        Text(featureText("Einmaliger Kauf über Apple, kein Abo. Du kannst ihn wiederholen, sooft du willst. Alle Funktionen bleiben auch ohne Kaffee kostenlos. Unter 18? Frag vorher deine Eltern.",
                         "One-time purchase through Apple, no subscription. Repeat it whenever you like. All features stay free without a coffee. Under 18? Ask your parents first."))
            .font(.footnote).foregroundColor(AppColor.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, RVSpacing.xxl)
    }

    private var previewSection: some View {
        VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Nur für Admins: Animation ansehen", "Admins only: preview animation"))
            RVGroup {
                ForEach(CoffeeSize.allCases) { size in
                    Button { onPreview(size) } label: { RVListRow(icon: "play.circle", title: title(size), showsChevron: false) }.buttonStyle(.plain)
                    if size != .large { RVDivider() }
                }
            }
        }
    }
}

/// Gezeichnete Tasse in drei Größen und Füllständen.
private struct CoffeeCupIcon: View {
    let size: CoffeeSize
    @Environment(\.colorScheme) private var scheme

    private var scale: CGFloat { [.small: 0.62, .medium: 0.8, .large: 1][size] ?? 1 }

    var body: some View {
        Canvas { context, canvas in
            var c = context
            let unit = canvas.width / 116 * scale
            // Alle Tassen stehen auf derselben Linie.
            c.translateBy(x: canvas.width / 2 - 8 * unit, y: canvas.height - 50 * unit)
            c.scaleBy(x: unit, y: unit)
            CoffeeMugDrawing(fill: CGFloat(size.rawValue) / 3, edge: scheme == .dark ? CoffeePalette.glass : CoffeePalette.brown).draw(in: c)
        }
        .accessibilityHidden(true)
    }
}
