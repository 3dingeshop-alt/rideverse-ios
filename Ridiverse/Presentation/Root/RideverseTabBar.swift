import SwiftUI

/// Höhe der schwebenden Tab-Leiste (0, solange sie ausgeblendet ist, z. B. bei sichtbarer Tastatur).
struct RVTabBarHeightPreference: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Zählt, wie viele Bildschirme die Tab-Leiste gerade ausblenden wollen (z. B. das Profilmenü mit seinen Unterseiten).
@MainActor final class TabBarVisibility: ObservableObject {
    static let shared = TabBarVisibility()
    @Published private(set) var hiders = 0
    var hidden: Bool { hiders > 0 }
    func add() { hiders += 1 }
    func remove() { hiders = max(0, hiders - 1) }
}

/// Als `@StateObject` in einem Bildschirm halten: blendet die Tab-Leiste aus, solange der Bildschirm im Navigationsstapel lebt.
@MainActor final class TabBarHider: ObservableObject {
    private let active: Bool
    /// `active: false`, wenn derselbe Bildschirm als Tab dient (Postfach) und die Leiste sichtbar bleiben muss.
    init(active: Bool = true) { self.active = active; if active { TabBarVisibility.shared.add() } }
    deinit { if active { Task { @MainActor in TabBarVisibility.shared.remove() } } }
}

private struct RVTabBarHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// Von `RootView` gesetzt; `ShortsPagerView` liest sie, um Name, Beschreibung und Menü über der Leiste zu halten.
    var rvTabBarHeight: CGFloat {
        get { self[RVTabBarHeightKey.self] }
        set { self[RVTabBarHeightKey.self] = newValue }
    }
}

/// V15-Tab-Leiste: flach über die volle Breite. Unter dem Symbol des ausgewählten Tabs liegt eine weiche Akzent-Pille,
/// die beim Wechsel zum nächsten Tab gleitet. Android (`RideverseTabBar.kt`) folgt beim Android-Umbau.
/// Die native Tab-Leiste wird in `RootView` ausgeblendet; Auswahl und Zustand der Tabs bleiben bei `TabView`.
struct RideverseTabBar: View {
    @Binding var selection: AppTab
    let rideActive: Bool
    /// Zweitaktkalender nur für Nutzer mit Simson.
    var showsZweitakt: Bool = true
    /// Kaffee erst, wenn die Käufe freigegeben sind (`CoffeeStore.isVisible`).
    var showsCoffee: Bool = false
    @Namespace private var pillSpace

    private struct Item {
        let tab: AppTab
        let title: String
        let icon: String
    }

    /// Start · Karte · (+) · Garage · (Zweitakt) · (Kaffee) · Profil. Garage (mit Reparatur) ist immer da.
    private var items: [Item] {
        [
            Item(tab: .feed, title: featureText("Start", "Home"), icon: "house"),
            Item(tab: .map, title: featureText("Karte", "Map"), icon: "map"),
            Item(tab: .garage, title: "Garage", icon: "wrench.and.screwdriver"),
        ]
        + (showsZweitakt ? [Item(tab: .zweitakt, title: "Zweitakt", icon: "asset:TabCalendar2T")] : [])
        + [Item(tab: .profile, title: "Profil", icon: "person.circle")]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.tab) { index, item in
                TabButton(
                    title: item.title,
                    icon: item.icon,
                    selected: selection == item.tab,
                    showDot: item.tab == .map && rideActive,
                    badge: 0,
                    pillSpace: pillSpace
                ) {
                    // Erneutes Tippen auf „Profil“ führt aus der Werkstatt zurück zum Profil.
                    if item.tab == .profile && selection == .profile { ProfileRouter.shared.rootRequest += 1 }
                    if selection != item.tab { RVHaptic.light() }
                    withAnimation(RVMotion.settle) { selection = item.tab }
                }
                // Der Upload ist eine eigene, zentrale Aktion und kein Tab. Er bleibt auch für kostenlose Konten sichtbar;
                // das serverseitige Kontingent entscheidet erst im Erstellen-Dialog über die tatsächliche Freigabe.
                if index == 1 {
                    CreateButton { CreateRequest.shared.pending = true }
                }
                // Der Kaffee ist wie das „+“ eine Aktion und kein Tab; er steht immer direkt vor dem Profil.
                if showsCoffee && index == items.count - 2 {
                    CoffeeButton { CoffeeStore.shared.open() }
                }
            }
        }
        .padding(.horizontal, RVSpacing.xs)
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        // Flach über die volle Breite wie bei TikTok, mit feiner Linie oben.
        .background(AppColor.background.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
        // Höhe der Leiste melden: der Video-Feed läuft unter ihr weiter und hält seine Bedienelemente darüber frei.
        .background(GeometryReader { Color.clear.preference(key: RVTabBarHeightPreference.self, value: $0.size.height) })
    }

    /// Erstellen: gefüllte Fläche in der Akzentfarbe mit Plus – die einzige satte Farbe in der Leiste.
    private struct CreateButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppColor.onBrand)
                    .frame(width: 44, height: 32)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle(scale: 0.88))
            .accessibilityLabel(Text(featureText("Neuen Beitrag erstellen", "Create a new post")))
        }
    }

    /// Unterstützen: farbige Tasse, damit sie auffällt, ohne etwas zu verdecken.
    private struct CoffeeButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                VStack(spacing: 3) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppColor.orange)
                        .frame(height: 28)
                    Text(featureText("Kaffee", "Coffee"))
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundColor(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle(scale: 0.9))
            .accessibilityLabel(Text(featureText("Kaffee ausgeben", "Buy us a coffee")))
        }
    }

    private struct TabButton: View {
        let title: String
        let icon: String
        let selected: Bool
        let showDot: Bool
        let badge: Int
        let pillSpace: Namespace.ID
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                VStack(spacing: 3) {
                    ZStack {
                        if selected {
                            Capsule().fill(AppColor.accentSoft)
                                .frame(width: 48, height: 28)
                                .matchedGeometryEffect(id: "pill", in: pillSpace)
                        }
                        if icon.hasPrefix("asset:") {
                            // Eigenes Symbol aus dem Asset-Katalog (Schablone, wird wie die SF-Symbole eingefärbt).
                            Image(String(icon.dropFirst(6))).renderingMode(.template).resizable().scaledToFit()
                                .frame(width: 23, height: 23)
                        } else {
                            Image(systemName: selected && UIImage(systemName: icon + ".fill") != nil ? icon + ".fill" : icon)
                                .font(.system(size: 19, weight: selected ? .semibold : .regular))
                        }
                        if badge > 0 {
                            Text(badge > 9 ? "9+" : "\(badge)")
                                .font(.caption2.weight(.bold)).foregroundColor(.white)
                                .padding(.horizontal, RVSpacing.xs).background(AppColor.heart, in: Capsule())
                                .offset(x: 14, y: -8)
                        }
                        if showDot {
                            Circle()
                                .fill(AppColor.signal)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().stroke(AppColor.background, lineWidth: 1.5))
                                .offset(x: 13, y: -9)
                        }
                    }
                    .frame(height: 28)
                    // Kleine Beschriftung unter jedem Symbol (besser auffindbar als nur Symbole).
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 10, weight: selected ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundColor(selected ? AppColor.accent : AppColor.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle(scale: 0.9))
            .animation(RVMotion.settle, value: selected)
            .accessibilityLabel(Text(LocalizedStringKey(title)))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
    }
}
