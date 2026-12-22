import SwiftUI

/// Konto → „Geburtsdatum ändern“. Der Server entscheidet; die App zeigt nur an, was möglich ist.
struct BirthDateView: View {
    @EnvironmentObject var auth: AuthViewModel
    @State private var date = Date()
    @State private var stored: Int64 = 0
    @State private var nextChange: Date?
    @State private var loaded = false
    @State private var busy = false
    @State private var confirming = false
    @State private var message: String?
    @State private var failed = false

    private let repository = BirthDateRepository()

    /// Wie bei der Registrierung: ab 1970 und mindestens 12 Jahre alt.
    private var range: ClosedRange<Date> {
        let oldest = BirthDateRepository.date(forEpochDay: 0)
        let youngest = Calendar.current.date(byAdding: .year, value: -AgeMode.minRegistrationAge, to: Date()) ?? Date()
        return oldest...youngest
    }

    private var canSave: Bool {
        loaded && !busy && nextChange == nil && BirthDateRepository.epochDay(for: date) != stored
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Nur du siehst dein Geburtsdatum. Es bestimmt, welche Funktionen für dein Alter frei sind.",
                                 "Only you can see your date of birth. It decides which features are available at your age."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                picker
                if let nextChange { cooldownText(nextChange) }
                if let message {
                    Text(message).font(.footnote).foregroundColor(failed ? AppColor.error : AppColor.accent)
                }
                saveButton
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Geburtsdatum", "Date of birth"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert(featureText("Geburtsdatum ändern?", "Change date of birth?"), isPresented: $confirming) {
            Button(featureText("Ändern", "Change")) { Task { await save() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(confirmText)
        }
    }

    private var picker: some View {
        DatePicker(featureText("Geburtsdatum", "Date of birth"), selection: $date, in: range, displayedComponents: .date)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .disabled(!loaded || busy || nextChange != nil)
    }

    private func cooldownText(_ next: Date) -> some View {
        let day = next.formatted(date: .long, time: .omitted)
        return Text(featureText("Wieder änderbar ab \(day).", "You can change it again from \(day)."))
            .font(.footnote).foregroundColor(AppColor.textSecondary)
    }

    private var confirmText: String {
        let day = date.formatted(date: .long, time: .omitted)
        return day + "\n" + featureText("Danach geht es erst in 90 Tagen wieder.", "After that you have to wait 90 days.")
    }

    private var saveButton: some View {
        Button { confirming = true } label: {
            Text(busy ? featureText("Wird gespeichert …", "Saving …") : featureText("Speichern", "Save"))
                .font(.headline).foregroundColor(AppColor.onBrand)
                .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.m)
                .background(AppColor.pulse.opacity(canSave ? 1 : 0.4), in: Capsule())
        }
        .disabled(!canSave)
    }

    private func load() async {
        guard !loaded, let user = auth.currentUser else { return }
        stored = user.birthDateEpochDay
        let limits = range
        let current = stored > 0 ? BirthDateRepository.date(forEpochDay: stored) : limits.upperBound
        date = min(max(current, limits.lowerBound), limits.upperBound)
        nextChange = await repository.nextChange(uid: user.uid)
        loaded = true
    }

    private func showNewAge(_ day: Int64) {
        auth.currentUser?.birthDateEpochDay = day
        let age = Calendar.current.dateComponents([.year], from: date, to: Date()).year ?? 0
        if let mode = AgeMode.fromAge(age) { auth.currentUser?.ageMode = mode }
    }

    private func save() async {
        guard canSave, let uid = auth.currentUser?.uid else { return }
        busy = true
        message = nil
        defer { busy = false }
        let day = BirthDateRepository.epochDay(for: date)
        do {
            try await repository.change(epochDay: day)
            stored = day
            failed = false
            message = featureText("Gespeichert.", "Saved.")
            if auth.currentUser?.uid == uid { showNewAge(day) }
            nextChange = await repository.nextChange(uid: uid)
        } catch {
            failed = true
            message = error.localizedDescription
            if case BirthDateError.cooldown(let next) = error {
                nextChange = next
                message = nil
            }
        }
    }
}
