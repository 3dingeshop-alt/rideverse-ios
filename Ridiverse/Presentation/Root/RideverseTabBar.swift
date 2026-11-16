import SwiftUI

/// V2-Tab-Leiste: schwebende, abgerundete Glasfläche mit Randlinie. Der ausgewählte Tab bekommt eine weiche
/// Akzent-Pille, ein gefülltes Symbol und federt beim Wechsel. Spiegel zu Android `RideverseTabBar.kt`.
/// Die native Tab-Leiste wird in `RootView` ausgeblendet; Auswahl und Zustand der Tabs bleiben bei `TabView`.
struct RideverseTabBar: View {
    @Binding var selection: AppTab
    let rideActive: Bool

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
            Item(tab: .feedback, title: "Feedback", icon: "text.bubble"),
            Item(tab: .profile, title: "Profil", icon: "person.circle"),
        ]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.tab) { index, item in
                // TikTok-Stil: Das „+“ sitzt in der Mitte der Leiste und öffnet „Beitrag erstellen“.
                if index == items.count / 2 {
                    Button {
                        CreateRequest.shared.pending = true
                        withAnimation(RVMotion.settle) { selection = .feed }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundColor(AppColor.onBrand)
                            .frame(width: 46, height: 32)
                            .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .frame(maxWidth: .infinity).frame(height: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(RVPressStyle(scale: 0.9))
                    .accessibilityLabel(Text(featureText("Beitrag erstellen", "Create post")))
                }
                TabButton(
                    title: item.title,
                    icon: item.icon,
                    selected: selection == item.tab,
                    showDot: item.tab == .safety && rideActive
                ) {
                    withAnimation(RVMotion.settle) { selection = item.tab }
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
                        Image(systemName: selected ? icon + ".fill" : icon)
                            .font(.system(size: 20, weight: .medium))
                            .scaleEffect(selected ? 1.08 : 1)
                        if showDot {
                            Circle()
                                .fill(AppColor.pulse)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(AppColor.surface, lineWidth: 1.5))
                                .offset(x: 14, y: -9)
                        }
                    }
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 10, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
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
