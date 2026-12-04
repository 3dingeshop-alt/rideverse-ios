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

/// V2-Tab-Leiste: schwebende, abgerundete Glasfläche mit Randlinie. Der ausgewählte Tab bekommt eine weiche
/// Akzent-Pille, ein gefülltes Symbol und federt beim Wechsel. Spiegel zu Android `RideverseTabBar.kt`.
/// Die native Tab-Leiste wird in `RootView` ausgeblendet; Auswahl und Zustand der Tabs bleiben bei `TabView`.
struct RideverseTabBar: View {
    @Binding var selection: AppTab
    let rideActive: Bool
    /// Zweitaktkalender nur für Nutzer mit Simson.
    var showsZweitakt: Bool = true
    @StateObject private var badge = ChatBadgeViewModel()

    private struct Item {
        let tab: AppTab
        let title: String
        let icon: String
    }

    private var items: [Item] {
        [
            Item(tab: .feed, title: featureText("Start", "Home"), icon: "house"),
            Item(tab: .safety, title: featureText("Fahrt", "Ride"), icon: "cross.case"),
            Item(tab: .garage, title: "Garage", icon: "wrench.and.screwdriver"),
        // Der Zweitaktkalender (Partner) hat den Advent-Tab abgelöst; der Adventskalender liegt im eigenen Profil.
        ] + (showsZweitakt ? [Item(tab: .zweitakt, title: "Zweitakt", icon: "asset:TabCalendar2T")] : []) + [
            Item(tab: .inbox, title: featureText("Postfach", "Inbox"), icon: "bubble.left"),
            Item(tab: .profile, title: "Profil", icon: "person.circle"),
        ]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.tab) { index, item in
                TabButton(
                    title: item.title,
                    icon: item.icon,
                    selected: selection == item.tab,
                    showDot: item.tab == .safety && rideActive,
                    badge: item.tab == .inbox ? badge.count : 0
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
            }
        }
        .padding(.horizontal, RVSpacing.xs)
        .frame(height: 62)
        // V3: schwebende Leiste mit Weichzeichnung (Inhalt scheint durch), feine Kante, weicher Schatten.
        .background(.ultraThinMaterial, in: Capsule())
        .background(AppColor.glassTint, in: Capsule())
        .overlay(Capsule().stroke(AppColor.glassBorder, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(.horizontal, RVSpacing.m)
        .padding(.top, RVSpacing.s)
        .padding(.bottom, RVSpacing.xs)
        // Höhe der Leiste melden: der Video-Feed läuft unter ihr weiter und hält seine Bedienelemente darüber frei.
        .background(GeometryReader { Color.clear.preference(key: RVTabBarHeightPreference.self, value: $0.size.height) })
        .onAppear { badge.start() }
    }

    /// Erstellen-Knopf im TikTok-Stil: helle Pille mit zwei farbigen Kanten (Akzent links, zweiter Akzent rechts).
    private struct CreateButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                ZStack {
                    Capsule().fill(AppColor.pulse).frame(width: 46, height: 32).offset(x: -3)
                    Capsule().fill(AppColor.secondary).frame(width: 46, height: 32).offset(x: 3)
                    Capsule().fill(AppColor.textPrimary).frame(width: 44, height: 32)
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundColor(AppColor.background)
                }
                .frame(width: 56, height: 44)
            }
            .buttonStyle(RVPressStyle(scale: 0.88))
            .accessibilityLabel(Text(featureText("Neuen Beitrag erstellen", "Create a new post")))
            .frame(maxWidth: .infinity)
        }
    }

    private struct TabButton: View {
        let title: String
        let icon: String
        let selected: Bool
        let showDot: Bool
        let badge: Int
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                VStack(spacing: 3) {
                    ZStack {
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
                    .frame(height: 24)
                    .scaleEffect(selected ? 1.06 : 1)
                    // V3: kleine Beschriftung unter jedem Symbol (besser auffindbar als nur Symbole).
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 10, weight: selected ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundColor(selected ? AppColor.textPrimary : AppColor.textSecondary)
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
