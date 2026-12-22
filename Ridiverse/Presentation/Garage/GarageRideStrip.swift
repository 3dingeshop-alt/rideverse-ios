import SwiftUI

/// Zahlen für die Fahrtenkarte: letzte sieben Tage, Wochenziel, Serie und Höchstgeschwindigkeit.
/// Liest nur das Fahrtenbuch auf dem Gerät (`RideLog`, `RideProgressStore`), nichts wird übertragen.
struct RideSummary: Equatable {
    struct Day: Identifiable, Equatable {
        let date: Date
        let meters: Double
        var id: Date { date }
    }

    var progress = RideProgress()
    /// Die letzten sieben Tage, heute zuletzt.
    var days: [Day] = []
    var weekMeters: Double = 0
    var streak = 0
    var recentTopSpeedMps: Double = 0
    /// Die neueste Fahrt ist höchstens zwei Tage alt und war die weiteste bisher.
    var hasFreshRecord = false

    var hasRides: Bool { progress.rideCount > 0 }
    var sevenDayMeters: Double { days.reduce(0) { $0 + $1.meters } }

    static func load(now: Date = Date()) -> RideSummary {
        let progress = RideProgressStore.sync()
        let rides = RideLog.load()
        let calendar = RideProgress.calendar
        let today = calendar.startOfDay(for: now)
        let days: [Day] = (0..<7).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map { Day(date: $0, meters: progress.meters(on: $0)) }
        }
        let from = days.first?.date ?? today
        var summary = RideSummary()
        summary.progress = progress
        summary.days = days
        summary.weekMeters = progress.weekMeters(containing: now)
        summary.streak = progress.streakWeeks(now: now)
        summary.recentTopSpeedMps = rides.filter { $0.startedAt >= from }.map { $0.maxSpeedMps }.max() ?? 0
        if let latest = rides.first {
            summary.hasFreshRecord = progress.rideCount > 1 && latest.distanceMeters >= progress.longestMeters
                && now.timeIntervalSince(latest.startedAt) < 2 * 24 * 60 * 60
        }
        return summary
    }

    static func km(_ meters: Double) -> String {
        let value = meters / 1000
        return String(format: value < 100 ? "%.1f" : "%.0f", locale: Locale.current, value)
    }
    static func kmh(_ mps: Double) -> String { String(format: "%.0f", mps * 3.6) }
}

/// V15: Fahrtenkarte in der Garage – Wochenziel als Ring, die letzten sieben Tage als Balken, darunter Kilometer und Spitze.
struct GarageRideStrip: View {
    let summary: RideSummary
    @AppStorage(RideProgressStore.goalKey) private var goalKm = RideProgressStore.defaultGoalKm

    var body: some View {
        if summary.hasRides {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                HStack(spacing: RVSpacing.l) {
                    RideGoalRing(meters: summary.weekMeters, goalKm: goalKm, size: 84)
                    RideWeekBars(days: summary.days).frame(height: 84)
                }
                HStack(alignment: .top, spacing: 0) {
                    RVStat(value: RideSummary.km(summary.sevenDayMeters), label: featureText("km in 7 Tagen", "km in 7 days")).frame(maxWidth: .infinity)
                    RVStat(value: RideSummary.kmh(summary.recentTopSpeedMps), label: featureText("km/h Spitze", "km/h top")).frame(maxWidth: .infinity)
                    RVStat(value: RideSummary.km(summary.progress.totalMeters), label: featureText("km gesamt", "km total")).frame(maxWidth: .infinity)
                }
                if let note { Label(note.text, systemImage: note.icon).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent) }
            }
            .padding(.vertical, RVSpacing.xs)
        } else {
            HStack(spacing: RVSpacing.m) {
                RVIconTile(icon: "road.lanes", tint: AppColor.accent, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(featureText("Noch keine Fahrten", "No rides yet")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    Text(featureText("Zeichne eine Fahrt auf und sammle Kilometer, Rekorde und Abzeichen.", "Record a ride to collect distance, records and badges."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
        }
    }

    /// Höchstens ein Hinweis: neuer Rekord vor Serie.
    private var note: (icon: String, text: String)? {
        if summary.hasFreshRecord { return ("trophy.fill", featureText("Neuer Rekord: deine weiteste Fahrt", "New record: your longest ride")) }
        if summary.streak > 1 { return ("flame.fill", featureText("\(summary.streak) Wochen in Folge gefahren", "Rode \(summary.streak) weeks in a row")) }
        return nil
    }
}

/// Ring für das Wochenziel (Montag bis Sonntag). Füllt sich beim Erscheinen einmal; bei „Bewegung reduzieren“ sofort.
struct RideGoalRing: View {
    let meters: Double
    let goalKm: Int
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    private var fraction: Double { min(1, meters / 1000 / Double(max(1, goalKm))) }
    private var line: CGFloat { size * 0.1 }

    var body: some View {
        ZStack {
            Circle().stroke(AppColor.surfaceRaised, lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(shown))
                .stroke(AppColor.brandGradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if fraction >= 1 {
                    Image(systemName: "checkmark").font(.headline.weight(.heavy)).foregroundColor(AppColor.accent)
                } else {
                    Text(RideSummary.km(meters)).font(RVType.number).foregroundColor(AppColor.textPrimary).lineLimit(1).minimumScaleFactor(0.5)
                }
                Text(featureText("von \(goalKm) km", "of \(goalKm) km")).font(.caption2).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(line * 1.6)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .onAppear { fill() }
        .onChange(of: fraction) { _ in fill() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(featureText("Wochenziel: \(RideSummary.km(meters)) von \(goalKm) Kilometern", "Weekly goal: \(RideSummary.km(meters)) of \(goalKm) kilometres"))
    }

    private func fill() {
        if reduceMotion { shown = fraction } else { withAnimation(.easeOut(duration: 0.8)) { shown = fraction } }
    }
}

/// Kilometer der letzten sieben Tage als schmale Balken; heute ist hervorgehoben.
struct RideWeekBars: View {
    let days: [RideSummary.Day]
    var showsValues = false

    private var top: Double { max(days.map { $0.meters }.max() ?? 0, 1) }

    var body: some View {
        HStack(alignment: .bottom, spacing: RVSpacing.s) {
            ForEach(days) { day in
                let isToday = day.id == days.last?.id
                VStack(spacing: RVSpacing.xs) {
                    if showsValues {
                        Text(day.meters > 0 ? RideSummary.km(day.meters) : " ").font(.caption2).foregroundColor(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(day.meters > 0 ? (isToday ? AppColor.pulse : AppColor.pulse.opacity(0.5)) : AppColor.surfaceRaised)
                                .frame(height: max(4, geo.size.height * CGFloat(day.meters / top)))
                        }
                    }
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(isToday ? .bold : .regular))
                        .foregroundColor(isToday ? AppColor.textPrimary : AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)) + ", " + RideSummary.km(day.meters) + " km")
            }
        }
    }
}
