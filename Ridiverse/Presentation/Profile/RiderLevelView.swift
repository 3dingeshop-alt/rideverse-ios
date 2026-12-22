import SwiftUI

/// Level: Fortschritt, Erklärung, wofür es XP gibt, der Weg nach oben, Auswahl von Farbe und Titel und was im Profil öffentlich ist.
struct RiderLevelView: View {
    let uid: String
    @ObservedObject private var store = RiderStore.shared
    @AppStorage(RiderStore.countRidesKey) private var countRides = false

    var body: some View {
        ScrollView {
            if let own = store.own(uid) {
                VStack(spacing: 0) {
                    RiderProgressCard(own: own, profile: store.profile(uid))
                    RiderLevelLegend()
                    actions(own)
                    RiderLevelPath(own: own)
                    plates(own)
                    titles(own)
                    sharing(own)
                }
                .padding(.bottom, RVSpacing.xxxl)
            } else {
                EmptyStateView(message: featureText("Level ist gerade nicht verfügbar.", "Levels are not available right now."))
            }
        }
        .background(RVBackdrop())
        .navigationTitle("Level")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toast($store.message)
        .task { await store.loadOwn(uid: uid) }
        .onDisappear { store.markLevelSeen(uid: uid) }
    }

    // MARK: Auswahl (nur Freigeschaltetes; alles Weitere zeigt der Weg darüber)

    private func plates(_ own: RiderOwn) -> some View {
        VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Deine Farbe wählen", "Choose your color"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: RVSpacing.s)], spacing: RVSpacing.s) {
                ForEach(RiderPlate.allCases.filter { own.isUnlocked($0) }) { plate in plateTile(plate, own) }
            }
            .padding(.horizontal, RVSpacing.l)
        }
    }

    private func plateTile(_ plate: RiderPlate, _ own: RiderOwn) -> some View {
        let selected = store.profile(uid)?.plate == plate
        return Button { store.choose(plate: plate) } label: {
            VStack(spacing: RVSpacing.s) {
                RiderPlateBadge(plate: plate, level: own.level)
                Text(plate.title)
                    .font(.caption).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(selected ? AppColor.accent : AppColor.glassBorder, lineWidth: selected ? 2 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle())
        .accessibilityLabel(plate.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func titles(_ own: RiderOwn) -> some View {
        let current = store.profile(uid)?.title
        return VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Deinen Titel wählen", "Choose your title"))
            RVGroup {
                titleRow(featureText("Ohne Titel", "No title"), selected: current == nil) { store.choose(title: nil) }
                ForEach(RiderTitle.allCases.filter { own.isUnlocked($0) }) { title in
                    RVDivider(inset: RVSpacing.l)
                    titleRow(title.title, selected: current == title) { store.choose(title: title) }
                }
            }
        }
    }

    private func titleRow(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: RVSpacing.s) {
                Text(name).font(.body).foregroundColor(AppColor.textPrimary)
                Spacer(minLength: RVSpacing.s)
                if selected {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundColor(AppColor.accent)
                }
            }
            .padding(.horizontal, RVSpacing.l)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: XP

    private func actions(_ own: RiderOwn) -> some View {
        // Einladen erscheint erst, wenn die Funktion in der App wieder an ist.
        let list = own.actions.filter { $0.kind != .invite || FeatureSwitch.invite }
        return VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Dafür gibt es XP", "How to earn XP"))
            RVGroup {
                ForEach(list) { action in
                    if action.id != list.first?.id { RVDivider() }
                    actionRow(action)
                }
                RVDivider()
                toggle(featureText("Fahrten zählen", "Count rides"),
                       featureText("Meldet nur, dass du heute gefahren bist. Strecke, Tempo und Ort bleiben auf deinem Gerät.", "Only reports that you rode today. Distance, speed and place stay on your device."),
                       Binding(get: { countRides }, set: { setCountRides($0) }))
            }
        }
    }

    private func actionRow(_ action: RiderAction) -> some View {
        HStack(spacing: RVSpacing.m) {
            RVIconTile(icon: action.kind.icon, tint: AppColor.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.kind.title).font(.body).foregroundColor(AppColor.textPrimary)
                Text(featureText("Heute \(action.today) von \(action.perDay)", "Today \(action.today) of \(action.perDay)")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: RVSpacing.s)
            Text("+\(action.xp)").font(.body.weight(.bold).monospacedDigit()).foregroundColor(AppColor.accent)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .accessibilityElement(children: .combine)
    }

    private func setCountRides(_ on: Bool) {
        countRides = on
        if on { Task { await store.loadOwn(uid: uid) } }
    }

    // MARK: Freigaben

    private func sharing(_ own: RiderOwn) -> some View {
        VStack(spacing: 0) {
            RVSectionHeader(title: featureText("Im Profil sichtbar", "Visible on your profile"))
            RVGroup {
                toggle("Level", featureText("Farbe und Titel", "Color and title"), Binding(get: { own.showLevel }, set: { store.setShowLevel($0) }))
                RVDivider(inset: RVSpacing.l)
                toggle(featureText("Abzeichen", "Badges"), featureText("Deine erreichten Fahrten-Abzeichen", "The ride badges you earned"), Binding(get: { own.sharesBadges }, set: { store.setSharing(.badges, $0) }))
                RVDivider(inset: RVSpacing.l)
                toggle(featureText("Wochenziel", "Weekly goal"), featureText("Ziel und Kilometer dieser Woche", "Goal and distance this week"), Binding(get: { own.sharesGoal }, set: { store.setSharing(.goal, $0) }))
                RVDivider(inset: RVSpacing.l)
                toggle(featureText("Rekorde", "Records"), featureText("Weiteste Fahrt und Gesamtstrecke", "Longest ride and total distance"), Binding(get: { own.sharesRecords }, set: { store.setSharing(.records, $0) }))
            }
            Text(featureText("Fahrzeuge gibst du in der Garage über „…“ frei. Standort, Routen, Höchstgeschwindigkeit und Versicherungsdaten werden nie gezeigt.",
                             "Share vehicles in the garage via “…”. Location, routes, top speed and insurance data are never shown."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
                .padding(.horizontal, RVSpacing.xl).padding(.top, RVSpacing.m)
        }
    }

    private func toggle(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body).foregroundColor(AppColor.textPrimary)
                Text(detail).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
        }
        .tint(AppColor.pulse)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
    }
}
