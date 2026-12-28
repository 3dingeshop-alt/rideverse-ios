import SwiftUI

/// Übersicht oben auf „Meine Fahrten“: Strecke groß, darunter Fahrzeit, Anzahl und Schnitt je Fahrt.
struct RideLogOverview: View {
    let rides: [RideRecord]
    let progress: RideProgress
    @State private var period: RideLogPeriod = .week

    var body: some View {
        let totals = RideLogMath.totals(period, rides: rides, progress: progress)
        RVGroup {
            VStack(spacing: RVSpacing.l) {
                Picker(featureText("Zeitraum", "Period"), selection: $period) {
                    ForEach(RideLogPeriod.allCases) { entry in Text(entry.title).tag(entry) }
                }
                .pickerStyle(.segmented)
                distance(totals)
                numbers(totals)
                if totals.isPartial { hint }
            }
            .padding(RVSpacing.l)
        }
    }

    private func distance(_ totals: RideLogTotals) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RVSpacing.xs) {
            Text(RideLogFormat.km(totals.meters)).font(RVType.display.monospacedDigit()).foregroundColor(AppColor.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("km").font(.headline).foregroundColor(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func numbers(_ totals: RideLogTotals) -> some View {
        let isTotal = period == .all
        let average = totals.count > 0 ? totals.meters / Double(totals.count) : 0
        // Fehlen ältere Fahrten im Fahrtenbuch, steht ein „+“ für „mindestens“.
        let time = RideLogFormat.duration(totals.seconds) + (totals.isPartial ? "+" : "")
        let count = "\(totals.count)" + (totals.isPartial && !isTotal ? "+" : "")
        return HStack(alignment: .top, spacing: RVSpacing.s) {
            RVStat(value: time, label: featureText("Fahrzeit", "Ride time")).frame(maxWidth: .infinity)
            RVStat(value: count, label: featureText("Fahrten", "Rides")).frame(maxWidth: .infinity)
            if isTotal || !totals.isPartial {
                RVStat(value: RideLogFormat.km(average), label: featureText("km je Fahrt", "km per ride")).frame(maxWidth: .infinity)
            }
        }
    }

    private var hint: some View {
        Text(featureText("Einzeln gespeichert bleiben die letzten \(RideLog.limit) Fahrten. In Werten mit „+“ fehlen ältere.",
                         "The last \(RideLog.limit) rides are kept individually. Values with “+” do not include older ones."))
            .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
    }
}

/// Ein Monat mit Summe und seinen Fahrten.
struct RideLogMonthSection: View {
    let month: RideLogMonth

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                RVSectionHeader(title: RideLogFormat.month(month.date))
                Text(RideLogFormat.rides(month.entries.count) + " · " + RideLogFormat.km(month.meters) + " km")
                    .font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                    .padding(.trailing, RVSpacing.l + RVSpacing.xs).padding(.bottom, RVSpacing.s - 2)
                    .layoutPriority(1)
            }
            RVGroup {
                ForEach(month.entries) { entry in
                    if entry.id != month.entries.first?.id { RVDivider(inset: RVSpacing.l + RideLogRow.tileWidth + RVSpacing.m) }
                    NavigationLink { RideDetailView(ride: entry.ride) } label: { RideLogRow(ride: entry.ride) }
                        .buttonStyle(RVPressStyle(scale: 0.99))
                }
            }
        }
    }
}

/// Eine Fahrt: links der Tag, dann Strecke mit Uhrzeit und Dauer, rechts das Tempo.
struct RideLogRow: View {
    static let tileWidth: CGFloat = 44
    let ride: RideRecord

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            dayTile
            VStack(alignment: .leading, spacing: 2) {
                Text(RideLogFormat.km(ride.distanceMeters) + " km").font(.headline).foregroundColor(AppColor.textPrimary)
                Text(RideLogFormat.time(ride.startedAt) + " · " + RideLogFormat.duration(ride.durationSeconds))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: RVSpacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text("Ø " + RideLogFormat.kmh(ride.averageSpeedMps)).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text(featureText("max. ", "max ") + RideLogFormat.kmh(ride.maxSpeedMps)).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.6))
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var dayTile: some View {
        VStack(spacing: 0) {
            Text(RideLogFormat.weekday(ride.startedAt)).font(.caption2.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            Text(RideLogFormat.day(ride.startedAt)).font(.headline).foregroundColor(AppColor.accent)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(width: Self.tileWidth, height: Self.tileWidth)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
    }
}
