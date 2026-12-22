import SwiftUI

/// Aussehen der Plaketten. Reine Verläufe ohne Bewegung – sie stehen in jedem Profil und sollen nichts kosten.
extension RiderPlate {
    var colors: [Color] {
        switch self {
        case .steel: return [Color(hex: 0x8E959E), Color(hex: 0x5B626B)]
        case .copper: return [Color(hex: 0xF0A677), Color(hex: 0xA6552B)]
        case .chrome: return [Color(hex: 0xF7F9FB), Color(hex: 0x9FA9B5), Color(hex: 0xE6EBF0)]
        case .enamel: return [Color(hex: 0x1F4FA8), Color(hex: 0x12306B)]
        case .carbon: return [Color(hex: 0x3A3D42), Color(hex: 0x111215)]
        case .neon: return [Color(hex: 0xFF3D9A), Color(hex: 0x7A2BFF)]
        case .gold: return [Color(hex: 0xFFE28A), Color(hex: 0xD19A1E)]
        case .aurora: return [Color(hex: 0x35E6B0), Color(hex: 0x3C8CFF), Color(hex: 0xA04DFF)]
        }
    }

    var foreground: Color {
        switch self {
        case .copper, .chrome, .gold, .aurora: return Color(hex: 0x14161A)
        case .steel, .enamel, .carbon, .neon: return .white
        }
    }

    var edge: Color {
        switch self {
        case .enamel, .carbon: return .white.opacity(0.7)
        case .neon: return Color(hex: 0xFFB3DC)
        default: return .white.opacity(0.35)
        }
    }
}

/// Kleine Level-Plakette, wie ein Typenschild.
struct RiderPlateBadge: View {
    let plate: RiderPlate
    let level: Int

    var body: some View {
        Text("LVL \(level)")
            .font(.caption.weight(.heavy).width(.expanded).monospacedDigit())
            .foregroundColor(plate.foreground)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.xs)
            .background(LinearGradient(colors: plate.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous).stroke(plate.edge, lineWidth: 1))
            .accessibilityLabel("Level \(level)")
    }
}

/// Level im eigenen Profil mit Fortschritt; Tippen öffnet Level, Freischaltungen und Freigaben. Ohne Serverantwort unsichtbar.
struct RiderLevelRow: View {
    let uid: String
    @ObservedObject private var store = RiderStore.shared

    var body: some View {
        content
            .task(id: uid) { await store.loadOwn(uid: uid) }
    }

    /// Der feste Rahmen sorgt dafür, dass `.task` auch dann läuft, wenn noch nichts zu sehen ist.
    private var content: some View {
        VStack(spacing: 0) {
            if let own = store.own(uid) {
                NavigationLink { RiderLevelView(uid: uid) } label: { row(own) }
                    .buttonStyle(RVPressStyle())
                    .padding(.horizontal, RVSpacing.l)
                    .padding(.bottom, RVSpacing.m)
            } else {
                Color.clear.frame(height: 0)
            }
        }
    }

    private func row(_ own: RiderOwn) -> some View {
        HStack(spacing: RVSpacing.m) {
            RiderPlateBadge(plate: store.profile(uid)?.plate ?? .steel, level: own.level)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                ProgressView(value: own.fraction).tint(AppColor.accent)
                Text(subtitle(own)).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            if store.hasNewLevel(uid: uid) { RVBadge(text: featureText("Neu", "New")) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.6))
        }
        .padding(RVSpacing.m)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(AppColor.glassBorder, lineWidth: 0.5))
        .contentShape(Rectangle())
    }

    private func subtitle(_ own: RiderOwn) -> String {
        guard let end = own.levelEnd else { return featureText("Höchstes Level erreicht", "Top level reached") }
        return featureText("Noch \(end - own.xp) XP bis Level \(own.level + 1)", "\(end - own.xp) XP to level \(own.level + 1)")
    }
}

/// Level und freiwillige Freigaben auf der Profilseite einer Person. Zeigt nur, was diese Person öffentlich gestellt hat.
struct RiderProfileSection: View {
    let uid: String
    @ObservedObject private var store = RiderStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            if let profile = store.profile(uid) {
                if let level = profile.level { levelLine(level, profile) }
                if !profile.vehicles.isEmpty { vehicles(profile.vehicles) }
                if profile.goalKm != nil || profile.totalKm > 0 { numbers(profile) }
                if !profile.badgeIds.isEmpty { badges(profile.badgeIds) }
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: uid) { await store.loadProfile(uid: uid) }
    }

    private func levelLine(_ level: Int, _ profile: RiderProfile) -> some View {
        HStack(spacing: RVSpacing.s) {
            RiderPlateBadge(plate: profile.plate, level: level)
            if let title = profile.title {
                Text(title.title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
            }
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private func vehicles(_ list: [PublicVehicle]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(list) { vehicle in PublicVehicleCard(vehicle: vehicle) }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    private func numbers(_ profile: RiderProfile) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if let goal = profile.goalKm {
                RVStat(value: "\(profile.weekKm ?? 0)/\(goal)", label: featureText("km diese Woche", "km this week")).frame(maxWidth: .infinity)
            }
            if profile.totalKm > 0 {
                RVStat(value: "\(profile.longestKm)", label: featureText("km weiteste Fahrt", "km longest ride")).frame(maxWidth: .infinity)
                RVStat(value: "\(profile.totalKm)", label: featureText("km gesamt", "km total")).frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private func badges(_ ids: [String]) -> some View {
        let earned = RideBadge.all(for: RideProgress()).filter { ids.contains($0.id) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                ForEach(earned) { badge in
                    Label(badge.title, systemImage: badge.icon)
                        .font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                        .background(AppColor.surfaceElevated, in: Capsule())
                }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }
}

private struct PublicVehicleCard: View {
    let vehicle: PublicVehicle

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            GaragePhoto(local: nil, url: vehicle.photoUrl) { image in
                ZStack {
                    if let image {
                        image.resizable().scaledToFill()
                    } else {
                        AppColor.surfaceRaised
                        Image(systemName: vehicle.category.symbolName).font(.title3.weight(.semibold)).foregroundColor(AppColor.accent)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                .contentShape(Rectangle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(vehicle.name).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(vehicle.subtitle).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            .frame(maxWidth: 160, alignment: .leading)
        }
        .padding(RVSpacing.s)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
