import SwiftUI

/// „Meine Termine“ ganz oben im Kalender: gemerkte Termine mit Countdown und freiwilliger Erinnerung.
struct ZweitaktMyEventsSection: View {
    /// Alle kommenden Termine (unabhängig von Region und Filtern).
    let events: [ZweitaktEvent]
    @ObservedObject private var favorites = ZweitaktFavorites.shared
    @ObservedObject private var reminders = ZweitaktReminders.shared
    @State private var message: String?

    private var mine: [ZweitaktEvent] {
        let saved = Set(favorites.ids)
        return events.filter { saved.contains($0.id) }.sorted { ($0.startDate, $0.name) < ($1.startDate, $1.name) }
    }

    var body: some View {
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                Label(featureText("MEINE TERMINE", "MY EVENTS") + " · \(mine.count)", systemImage: "star.fill")
                    .font(.footnote.weight(.heavy)).foregroundColor(AppColor.accent)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: RVSpacing.m) {
                        ForEach(mine) { card($0) }
                    }
                }
            }
            .alert(featureText("Erinnerung", "Reminder"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
    }

    private func card(_ event: ZweitaktEvent) -> some View {
        let reminded = reminders.ids.contains(event.id)
        return ZStack(alignment: .topTrailing) {
            NavigationLink(value: event) {
                VStack(alignment: .leading, spacing: RVSpacing.xs) {
                    Text(Self.countdown(event))
                        .font(.title3.weight(.heavy)).foregroundColor(AppColor.accent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.trailing, 36)
                    Text(event.name).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text([event.dayNumber + ". " + event.monthShort, event.ort].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                .frame(width: 184, height: 92, alignment: .topLeading)
                .padding(RVSpacing.m)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                .overlay(alignment: .leading) { Capsule().fill(AppColor.pulse).frame(width: 3).padding(.vertical, RVSpacing.l) }
            }
            .buttonStyle(RVPressStyle(scale: 0.97))
            Button {
                RVHaptic.light()
                Task { message = await reminders.toggle(event) }
            } label: {
                Image(systemName: reminded ? "bell.fill" : "bell")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(reminded ? AppColor.accent : AppColor.textSecondary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reminded ? featureText("Erinnerung ausschalten", "Turn reminder off") : featureText("An diesen Termin erinnern", "Remind me of this event"))
        }
    }

    private static func countdown(_ event: ZweitaktEvent, today: Date = Date()) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(event.startDate.prefix(10))) else { return event.startDate }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day ?? 0
        if days < 0 { return featureText("Läuft gerade", "On now") }
        if days == 0 { return featureText("Heute", "Today") }
        if days == 1 { return featureText("Morgen", "Tomorrow") }
        return featureText("in \(days) Tagen", "in \(days) days")
    }
}
