import Foundation

/// Auswertung des Fahrtenbuchs für „Meine Fahrten“. Liest nur (`RideLog`, `RideProgressStore`), speichert und überträgt nichts.
enum RideLogPeriod: CaseIterable, Identifiable {
    case week, month, all
    var id: Self { self }
    var title: String {
        switch self {
        case .week: return featureText("Woche", "Week")
        case .month: return featureText("Monat", "Month")
        case .all: return featureText("Gesamt", "Total")
        }
    }
}

struct RideLogTotals: Equatable {
    var meters: Double = 0
    var seconds: Double = 0
    var count = 0
    /// Das Fahrtenbuch behält nur die letzten Fahrten: Anzahl und Zeit sind dann Mindestwerte.
    var isPartial = false
}

struct RideLogEntry: Identifiable {
    /// Stelle im Fahrtenbuch (neueste zuerst); die Startzeit allein muss nicht eindeutig sein.
    let id: Int
    let ride: RideRecord
}

struct RideLogMonth: Identifiable {
    let id: String
    let date: Date
    var entries: [RideLogEntry]
    var meters: Double { entries.reduce(0) { $0 + RideLogMath.clean($1.ride.distanceMeters) } }
}

enum RideLogMath {
    /// Unbrauchbare Werte (negativ, unendlich, keine Zahl) zählen als 0, statt die Anzeige zum Absturz zu bringen.
    static func clean(_ value: Double) -> Double { value.isFinite && value > 0 ? value : 0 }

    static func totals(_ period: RideLogPeriod, rides: [RideRecord], progress: RideProgress, now: Date = Date()) -> RideLogTotals {
        let isFull = rides.count >= RideLog.limit
        var totals = RideLogTotals()
        switch period {
        case .all:
            totals = sum(rides)
            totals.isPartial = isFull && progress.rideCount > totals.count
            // Strecke und Anzahl stehen auch für ältere Fahrten im Fortschritt; die Fahrzeit nicht.
            totals.meters = max(totals.meters, clean(progress.totalMeters))
            totals.count = max(totals.count, progress.rideCount)
        case .week, .month:
            guard let interval = RideProgress.calendar.dateInterval(of: period == .week ? .weekOfYear : .month, for: now) else { return totals }
            totals = sum(rides.filter { $0.startedAt >= interval.start && $0.startedAt < interval.end })
            let oldest = rides.map { $0.startedAt }.min() ?? now
            totals.isPartial = isFull && oldest > interval.start
            totals.meters = max(totals.meters, clean(recordedMeters(progress, in: interval)))
        }
        return totals
    }

    private static func sum(_ rides: [RideRecord]) -> RideLogTotals {
        var totals = RideLogTotals()
        for ride in rides {
            totals.meters += clean(ride.distanceMeters)
            totals.seconds += clean(ride.durationSeconds)
            totals.count += 1
        }
        return totals
    }

    /// Tageskilometer aus dem Fortschritt; sie bleiben auch erhalten, wenn alte Fahrten aus dem Fahrtenbuch fallen.
    private static func recordedMeters(_ progress: RideProgress, in interval: DateInterval) -> Double {
        var meters: Double = 0
        var day = interval.start
        while day < interval.end {
            meters += progress.meters(on: day)
            guard let next = RideProgress.calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return meters
    }

    /// Neueste Monate zuerst, die Reihenfolge im Fahrtenbuch bleibt.
    static func months(_ rides: [RideRecord]) -> [RideLogMonth] {
        var months: [RideLogMonth] = []
        for (index, ride) in rides.enumerated() {
            let parts = RideProgress.calendar.dateComponents([.year, .month], from: ride.startedAt)
            let key = "\(parts.year ?? 0)-\(parts.month ?? 0)"
            let entry = RideLogEntry(id: index, ride: ride)
            if let position = months.firstIndex(where: { $0.id == key }) { months[position].entries.append(entry) }
            else { months.append(RideLogMonth(id: key, date: ride.startedAt, entries: [entry])) }
        }
        return months
    }
}

/// Einheitliche Schreibweise in Liste, Übersicht und Details.
enum RideLogFormat {
    static var locale: Locale { Locale(identifier: featureText("de_DE", "en_GB")) }

    /// Ab 100 km ohne Nachkommastelle.
    static func km(_ meters: Double, digits: Int = 1) -> String {
        let value = RideLogMath.clean(meters) / 1000
        return ShareCard.decimal(value, digits: value < 100 ? digits : 0)
    }

    static func kmh(_ mps: Double, digits: Int = 0) -> String { ShareCard.decimal(RideLogMath.clean(mps) * 3.6, digits: digits) + " km/h" }

    static func duration(_ seconds: Double) -> String {
        // Obergrenze nur als Schutz vor kaputten Werten (Umwandlung in eine ganze Zahl).
        let total = Int(min(RideLogMath.clean(seconds), 1_000_000_000))
        if total == 0 { return "0 min" }
        if total < 60 { return "< 1 min" }
        let hours = total / 3600, minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours) h \(minutes) min" : "\(minutes) min"
    }

    static func rides(_ count: Int) -> String { count == 1 ? featureText("1 Fahrt", "1 ride") : featureText("\(count) Fahrten", "\(count) rides") }
    static func month(_ date: Date) -> String { date.formatted(.dateTime.month(.wide).year().locale(locale)) }
    static func weekday(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).locale(locale)) }
    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().locale(locale)) }
    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour().minute().locale(locale)) }
}
