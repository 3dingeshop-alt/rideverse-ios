import Foundation
import FirebaseFirestore
import FirebaseFunctions

enum BirthDateError: LocalizedError {
    case tooYoung
    case cooldown(Date)
    case other(String)

    var errorDescription: String? {
        switch self {
        case .tooYoung:
            return featureText("RideVerse ist erst ab \(AgeMode.minRegistrationAge) Jahren erlaubt.", "RideVerse is only allowed from age \(AgeMode.minRegistrationAge).")
        case .cooldown(let date):
            let day = date.formatted(date: .long, time: .omitted)
            return featureText("Wieder änderbar ab \(day).", "You can change it again from \(day).")
        case .other(let text):
            return text
        }
    }
}

/// Geburtsdatum ändern. Prüfung, Altersstufe, 90-Tage-Grenze und Protokoll liegen beim Server (`functions/birth-date.js`).
struct BirthDateRepository {
    private static let cooldown: TimeInterval = 90 * 86_400

    /// Ab wann wieder geändert werden darf; `nil`, wenn es jetzt schon geht.
    func nextChange(uid: String) async -> Date? {
        let ref = Firestore.firestore().collection("users").document(uid).collection("private").document("birthDate")
        guard let data = try? await ref.getDocument().data(), let changedAt = data.optInt64("changedAt") else { return nil }
        let next = Date(timeIntervalSince1970: TimeInterval(changedAt) / 1000 + Self.cooldown)
        return next > Date() ? next : nil
    }

    func change(epochDay: Int64) async throws {
        let payload: [String: Any] = ["birthDateEpochDay": NSNumber(value: epochDay)]
        do {
            _ = try await Functions.functions(region: "europe-west3").httpsCallable("changeBirthDate").call(payload)
        } catch {
            throw Self.translate(error as NSError)
        }
    }

    private static func translate(_ error: NSError) -> BirthDateError {
        guard error.domain == FunctionsErrorDomain else {
            return .other(featureText("Das hat nicht geklappt. Bitte prüfe deine Verbindung.", "That did not work. Please check your connection."))
        }
        let details = error.userInfo[FunctionsErrorDetailsKey] as? [String: Any] ?? [:]
        let reason = details["reason"] as? String
        if reason == "TOO_YOUNG" { return .tooYoung }
        if reason == "COOLDOWN", let millis = details.optInt64("nextChangeAt") {
            return .cooldown(Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
        }
        return .other(error.localizedDescription)
    }

    // MARK: Kalendertag ↔ Tageszahl (unabhängig von Zeitzone und Uhrzeit)

    private static func calendar(utc: Bool) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        if utc { calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current }
        return calendar
    }

    static func epochDay(for date: Date) -> Int64 {
        let parts = calendar(utc: false).dateComponents([.year, .month, .day], from: date)
        let midnight = calendar(utc: true).date(from: parts) ?? date
        return Int64((midnight.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    static func date(forEpochDay day: Int64) -> Date {
        let midnight = Date(timeIntervalSince1970: TimeInterval(day) * 86_400)
        var parts = calendar(utc: true).dateComponents([.year, .month, .day], from: midnight)
        parts.hour = 12
        return calendar(utc: false).date(from: parts) ?? midnight
    }
}
