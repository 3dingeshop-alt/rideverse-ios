import SwiftUI

/// „Mein Fortschritt“: Wochenziel, letzte sieben Tage, Rekorde und Abzeichen aus den eigenen Fahrten. Alles bleibt auf dem Gerät.
struct RideProgressView: View {
    @State private var summary = RideSummary()
    @AppStorage(RideProgressStore.goalKey) private var goalKm = RideProgressStore.defaultGoalKm

    private var badges: [RideBadge] { RideBadge.all(for: summary.progress) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                goalCard.padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.m)

                RVSectionHeader(title: featureText("Letzte 7 Tage", "Last 7 days"))
                RideWeekBars(days: summary.days, showsValues: true)
                    .frame(height: 130)
                    .rvCard()
                    .padding(.horizontal, RVSpacing.l)

                RVSectionHeader(title: featureText("Deine Rekorde", "Your records"))
                RVGroup {
                    record("arrow.left.and.right", featureText("Weiteste Fahrt", "Longest ride"), RideSummary.km(summary.progress.longestMeters) + " km")
                    RVDivider()
                    record("speedometer", featureText("Höchstgeschwindigkeit", "Top speed"), RideSummary.kmh(summary.progress.topSpeedMps) + " km/h")
                    RVDivider()
                    record("flame.fill", featureText("Beste Wochenserie", "Best weekly streak"), weeks(summary.progress.bestStreak))
                    RVDivider()
                    record("sum", featureText("Alle Fahrten zusammen", "All rides combined"), RideSummary.km(summary.progress.totalMeters) + " km")
                }

                RVSectionHeader(title: featureText("Abzeichen", "Badges") + " · \(badges.filter { $0.isEarned }.count)/\(badges.count)")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 3), spacing: RVSpacing.s) {
                    ForEach(badges) { badge in RideBadgeTile(badge: badge) }
                }
                .padding(.horizontal, RVSpacing.l)

                RVGroup {
                    NavigationLink { RideLogView() } label: {
                        RVListRow(icon: "list.bullet", title: featureText("Alle Fahrten ansehen", "See all rides"), subtitle: featureText("Route, Dauer und Tempo", "Route, duration and speed"))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, RVSpacing.xl)

                Text(featureText("Gezählt werden Fahrten, die du mit „Fahrt & Sturzerkennung“ auf der Karte aufzeichnest. Alles bleibt auf deinem Gerät, außer du gibst es unter „Level“ für dein Profil frei.",
                                 "Rides you record with “Ride & fall detection” on the map are counted. Everything stays on your device unless you share it on your profile under “Level”."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    .padding(RVSpacing.xl)
            }
            .padding(.bottom, RVSpacing.xxxl)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Mein Fortschritt", "My progress"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { summary = RideSummary.load() }
    }

    private var goalCard: some View {
        HStack(spacing: RVSpacing.xl) {
            RideGoalRing(meters: summary.weekMeters, goalKm: goalKm, size: 120)
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                Text(featureText("Wochenziel", "Weekly goal")).font(RVType.section).foregroundColor(AppColor.accent)
                Text(goalText).font(.subheadline).foregroundColor(AppColor.textPrimary).fixedSize(horizontal: false, vertical: true)
                Menu {
                    ForEach(RideProgressStore.goalChoices, id: \.self) { choice in
                        Button { goalKm = choice; RVHaptic.light() } label: {
                            if choice == goalKm { Label("\(choice) km", systemImage: "checkmark") } else { Text("\(choice) km") }
                        }
                    }
                } label: {
                    Label(featureText("Ziel ändern", "Change goal"), systemImage: "slider.horizontal.3")
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                        .background(AppColor.surfaceRaised, in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .rvCard()
    }

    private var goalText: String {
        let left = Double(goalKm) * 1000 - summary.weekMeters
        if left <= 0 { return featureText("Geschafft! Dein Ziel für diese Woche ist erreicht.", "Done! You reached this week’s goal.") }
        let rest = featureText("Noch \(RideSummary.km(left)) km bis Sonntag.", "\(RideSummary.km(left)) km to go until Sunday.")
        return summary.streak > 0 ? rest + " " + featureText("Serie: ", "Streak: ") + weeks(summary.streak) + "." : rest
    }

    private func weeks(_ count: Int) -> String { count == 1 ? featureText("1 Woche", "1 week") : featureText("\(count) Wochen", "\(count) weeks") }

    private func record(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: RVSpacing.m) {
            RVIconTile(icon: icon, tint: AppColor.accent)
            Text(title).font(.body).foregroundColor(AppColor.textPrimary)
            Spacer(minLength: RVSpacing.s)
            Text(value).font(.body.weight(.bold).monospacedDigit()).foregroundColor(AppColor.textPrimary)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
        .accessibilityElement(children: .combine)
    }
}

/// Ein Abzeichen: erreicht in Markenfarbe, sonst ruhig mit Fortschrittsbalken.
private struct RideBadgeTile: View {
    let badge: RideBadge

    var body: some View {
        VStack(spacing: RVSpacing.s) {
            Image(systemName: badge.icon)
                .font(.title3.weight(.semibold))
                .foregroundColor(badge.isEarned ? AppColor.onBrand : AppColor.textSecondary)
                .frame(width: 48, height: 48)
                .background(badge.isEarned ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceRaised), in: Circle())
            Text(badge.title).font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
            if badge.isEarned {
                Text(featureText("Erreicht", "Earned")).font(.caption2).foregroundColor(AppColor.accent)
            } else {
                ProgressView(value: badge.fraction).tint(AppColor.accent)
            }
        }
        .padding(RVSpacing.m)
        .frame(maxWidth: .infinity, minHeight: 124)
        .rvGlass(cornerRadius: RVRadius.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.title + ", " + badge.detail)
        .accessibilityValue(badge.isEarned ? featureText("Erreicht", "Earned") : "\(Int(badge.fraction * 100)) %")
    }
}
