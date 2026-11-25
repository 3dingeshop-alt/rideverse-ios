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
    init() { TabBarVisibility.shared.add() }
    deinit { Task { @MainActor in TabBarVisibility.shared.remove() } }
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

    private struct Item {
        let tab: AppTab
        let title: String
        let icon: String
    }

    private var items: [Item] {
        [
            Item(tab: .feed, title: "Feed", icon: "play.rectangle"),
            Item(tab: .garage, title: "Garage", icon: "wrench.and.screwdriver"),
            Item(tab: .repair, title: "Reparatur", icon: "gearshape"),
            Item(tab: .safety, title: featureText("Fahrt", "Ride"), icon: "cross.case"),
        // Der Zweitaktkalender (Partner) hat den Advent-Tab abgelöst; der Adventskalender liegt im eigenen Profil.
        ] + (showsZweitakt ? [Item(tab: .zweitakt, title: "Zweitakt", icon: "asset:TabCalendar2T")] : []) + [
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
                    showDot: item.tab == .safety && rideActive
                ) {
                    withAnimation(RVMotion.settle) { selection = item.tab }
                }
                // Der Upload ist eine eigene, zentrale Aktion und kein Tab.  Sie muss auch
                // für kostenlose Konten sichtbar bleiben; das serverseitige Kontingent
                // entscheidet erst im Erstellen-Dialog über die tatsächliche Freigabe.
                if index == 2 {
                    CreateButton {
                        CreateRequest.shared.pending = true
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        .rvGlass(cornerRadius: 30)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        // Höhe der Leiste melden: der Video-Feed läuft unter ihr weiter und hält seine Bedienelemente darüber frei.
        .background(GeometryReader { Color.clear.preference(key: RVTabBarHeightPreference.self, value: $0.size.height) })
    }

    private struct CreateButton: View {
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Image(systemName: "plus")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundColor(AppColor.onBrand)
                    .frame(width: 48, height: 36)
                    .background(AppColor.brandGradient, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 1))
            }
            .buttonStyle(RVPressStyle(scale: 0.9))
            .accessibilityLabel(Text(featureText("Neuen Beitrag erstellen", "Create a new post")))
            .frame(maxWidth: .infinity)
        }
    }

    private struct TabButton: View {
        let title: String
        let icon: String
        let selected: Bool
        let showDot: Bool
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                VStack(spacing: 2) {
                    ZStack {
                        Capsule()
                            .fill(AppColor.accentSoft)
                            .frame(width: 52, height: 28)
                            .opacity(selected ? 1 : 0)
                            .scaleEffect(x: selected ? 1 : 0.6, y: 1)
                        if icon.hasPrefix("asset:") {
                            // Eigenes Symbol aus dem Asset-Katalog (Schablone, wird wie die SF-Symbole eingefärbt).
                            Image(String(icon.dropFirst(6))).renderingMode(.template).resizable().scaledToFit()
                                .frame(width: 24, height: 24)
                                .scaleEffect(selected ? 1.08 : 1)
                        } else {
                            Image(systemName: selected && UIImage(systemName: icon + ".fill") != nil ? icon + ".fill" : icon)
                                .font(.system(size: 20, weight: .medium))
                                .scaleEffect(selected ? 1.08 : 1)
                        }
                        if showDot {
                            Circle()
                                .fill(AppColor.pulse)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(AppColor.surface, lineWidth: 1.5))
                                .offset(x: 14, y: -9)
                        }
                    }
                    // Nur Symbole, keine Beschriftung (neues Design); der Name bleibt als Bedienhilfe erhalten.
                }
                .foregroundColor(selected ? AppColor.accent : AppColor.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle(scale: 0.92))
            .animation(RVMotion.settle, value: selected)
            .accessibilityLabel(Text(LocalizedStringKey(title)))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        }
    }
}
