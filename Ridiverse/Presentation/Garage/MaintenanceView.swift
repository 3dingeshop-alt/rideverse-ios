import SwiftUI

/// Pflege-Checkliste eines Fahrzeugs: abhaken, nächste Fälligkeit sehen, auf Wunsch erinnern lassen. Alles bleibt auf dem Gerät.
struct MaintenanceView: View {
    let vehicle: ScooterProfile
    @State private var statuses: [MaintenanceStatus] = []
    @State private var reminders = false
    @State private var plan = CarePlan()
    /// Aufgeklappter Punkt mit kurzer Anleitung.
    @State private var openHint: String?
    /// Stand vor dem Abhaken, damit sich ein versehentliches Tippen zurücknehmen lässt.
    @State private var before: [String: [String: MaintenanceEntry]] = [:]
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                RVSectionHeader(title: vehicle.displayName)
                RVGroup {
                    ForEach(statuses) { status in
                        if status.id != statuses.first?.id { RVDivider() }
                        row(status)
                    }
                }
                RVSectionHeader(title: featureText("Dein Pflegeplan", "Your care plan"))
                CarePlanPicker(plan: Binding(get: { plan }, set: { setPlan($0) }))
                    .padding(.horizontal, RVSpacing.l)
                RVGroup {
                    Toggle(isOn: Binding(get: { reminders }, set: { setReminders($0) })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(featureText("Ans Fällige erinnern", "Remind me when due")).font(.body).foregroundColor(AppColor.textPrimary)
                            Text(featureText("Eine Mitteilung zum nächsten fälligen Punkt", "One notification for the next due item")).font(.footnote).foregroundColor(AppColor.textSecondary)
                        }
                    }
                    .tint(AppColor.pulse)
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                }
                .padding(.top, RVSpacing.l)
                Text(featureText("Die Abstände sind Richtwerte. Maßgeblich ist die Betriebsanleitung deines Fahrzeugs. Kilometer zählen nur, wenn du Fahrten mit diesem Fahrzeug aufzeichnest.",
                                 "Intervals are guidelines. Your vehicle’s manual takes precedence. Distance only counts for rides you record with this vehicle."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                    .padding(RVSpacing.xl)
            }
            .padding(.bottom, RVSpacing.xxxl)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Pflege", "Maintenance"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toast($message)
        .onAppear { plan = CarePlanStore.plan(vehicle.id); reload(); reminders = MaintenanceStore.remindersOn(vehicle.id) }
    }

    private func row(_ status: MaintenanceStatus) -> some View {
        HStack(spacing: RVSpacing.m) {
            RVIconTile(icon: status.task.icon, tint: status.isDue ? AppColor.warning : AppColor.accent)
            Button { withAnimation(RVMotion.settle) { openHint = openHint == status.id ? nil : status.id } } label: { details(status) }
                .buttonStyle(.plain)
                .accessibilityHint(featureText("Zeigt eine kurze Anleitung", "Shows short instructions"))
            Spacer(minLength: RVSpacing.s)
            if before[status.id] != nil {
                Button(featureText("Rückgängig", "Undo")) { undo(status.id) }
                    .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                    .frame(minHeight: 44)
            } else {
                Button { complete(status.id) } label: {
                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundColor(AppColor.onBrand)
                        .frame(width: 36, height: 36).background(AppColor.pulse, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(RVPressStyle(scale: 0.85))
                .accessibilityLabel(featureText("Erledigt: ", "Done: ") + status.task.title)
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
    }

    private func details(_ status: MaintenanceStatus) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            Text(status.task.title).font(.body).foregroundColor(AppColor.textPrimary).fixedSize(horizontal: false, vertical: true)
            Text(MaintenanceText.due(status)).font(.footnote).foregroundColor(status.isDue ? AppColor.warning : AppColor.textSecondary)
            if status.entry != nil { ProgressView(value: min(1, status.used)).tint(status.isDue ? AppColor.warning : AppColor.accent) }
            if openHint == status.id && !status.task.hint.isEmpty {
                Text(status.task.hint).font(.footnote).foregroundColor(AppColor.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }

    /// Neue Stufe oder neues Ziel: Liste und Erinnerung passen sich sofort an, bereits Abgehaktes bleibt gespeichert.
    private func setPlan(_ value: CarePlan) {
        CarePlanStore.save(value, vehicleId: vehicle.id)
        withAnimation(RVMotion.settle) { plan = value; reload() }
        MaintenanceStore.reschedule(for: vehicle)
    }

    private func reload() { statuses = MaintenanceStore.statuses(for: vehicle) }

    private func complete(_ id: String) {
        var entries = MaintenanceStore.entries(vehicle.id)
        // Leeres Wörterbuch heißt: vorher gab es keinen Eintrag.
        var old: [String: MaintenanceEntry] = [:]
        if let entry = entries[id] { old[id] = entry }
        entries[id] = MaintenanceEntry(doneAt: Date(), meters: RideProgressStore.current().vehicleMeters[vehicle.id] ?? 0)
        save(entries) { before[id] = old }
        RVHaptic.success()
    }

    private func undo(_ id: String) {
        var entries = MaintenanceStore.entries(vehicle.id)
        entries[id] = before[id]?[id]
        save(entries) { before[id] = nil }
    }

    private func save(_ entries: [String: MaintenanceEntry], also change: () -> Void) {
        MaintenanceStore.save(entries, vehicleId: vehicle.id)
        withAnimation(RVMotion.settle) { change(); reload() }
        MaintenanceStore.reschedule(for: vehicle)
    }

    /// Schalter reagiert sofort; sind Mitteilungen in iOS aus, springt er mit Hinweis zurück.
    private func setReminders(_ on: Bool) {
        reminders = on
        Task { @MainActor in
            guard await MaintenanceStore.setReminders(on, for: vehicle) else {
                reminders = false
                message = featureText("Bitte Mitteilungen für RideVerse in den iOS-Einstellungen erlauben.", "Please allow notifications for RideVerse in iOS Settings.")
                return
            }
        }
    }
}

/// Kurze Texte zur Fälligkeit – für die Checkliste und die Zeile in der Garage.
enum MaintenanceText {
    static func due(_ status: MaintenanceStatus) -> String {
        guard status.entry != nil, let dueAt = status.dueAt else { return featureText("Noch nicht eingetragen – abhaken, wenn geprüft", "Not logged yet – tick once checked") }
        if status.isDue { return featureText("Jetzt fällig", "Due now") }
        let days = max(1, Int((dueAt.timeIntervalSinceNow / (24 * 60 * 60)).rounded(.up)))
        return days == 1 ? featureText("In 1 Tag wieder", "Again in 1 day") : featureText("In \(days) Tagen wieder", "Again in \(days) days")
    }

    /// Eine Zeile für die Garage: Fälliges zuerst, sonst der nächste Punkt.
    static func summary(_ statuses: [MaintenanceStatus]) -> String {
        let overdue = statuses.filter { $0.isDue }
        if overdue.count == 1, let only = overdue.first { return featureText("Jetzt fällig: ", "Due now: ") + only.task.title }
        if overdue.count > 1 { return featureText("\(overdue.count) Punkte sind fällig", "\(overdue.count) items are due") }
        let next = statuses.filter { $0.entry != nil }.max { $0.used < $1.used }
        guard let next else { return featureText("Checkliste anlegen und erinnern lassen", "Set up a checklist and reminders") }
        return next.task.title + " · " + due(next).lowercasedFirst
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
