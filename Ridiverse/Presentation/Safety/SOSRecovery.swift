import Foundation

/// Regeln und Merkzettel für ein SOS, das Serverfehler und einen App-Neustart übersteht. Ohne Firebase, damit es sich
/// einzeln prüfen lässt (`Tests/SOSRecoveryChecks.swift`).
enum SOSFailure {
    /// Fehlernummern wie in Firebase Functions.
    static let deadlineExceeded = 4
    static let failedPrecondition = 9

    /// Nur eine fachliche Absage (kein bestätigter Kontakt, SOS nicht eingerichtet) beendet den Alarm. „Kein Zugriff“ und
    /// „zu viele Anfragen“ kommen auch von einem abgeschalteten oder überlasteten Server: Dann wird weiter versucht.
    static func endsAlert(code: Int) -> Bool { code == failedPrecondition }

    /// Der Server hat geantwortet, nimmt den Alarm aber nicht an (im Unterschied zu fehlendem Netz).
    static func isServerTrouble(code: Int) -> Bool { code != deadlineExceeded }

    /// Pause vor dem nächsten Versuch in Sekunden.
    static func delay(afterAttempt attempt: Int) -> Double {
        switch attempt {
        case ..<1: return 2
        case 1: return 4
        case 2..<12: return 8
        default: return 20
        }
    }
}

/// Ein laufendes SOS, gemerkt für den Fall, dass die App beendet wird.
struct SOSActiveRecord: Codable, Equatable {
    /// So lange läuft ein Alarm höchstens (wie auf dem Server).
    static let lifetime: TimeInterval = 7200

    let uid: String
    let startedAt: Date
    let automatic: Bool
    /// Nummer beim Server, sobald er den Alarm bestätigt hat.
    var incidentId: String?

    func isCurrent(uid: String?, now: Date) -> Bool {
        let age = now.timeIntervalSince(startedAt)
        return uid == self.uid && age >= 0 && age < Self.lifetime
    }
}

/// Ein Abbruch, den der Server noch nicht bestätigt hat.
struct SOSStopRecord: Codable, Equatable {
    let uid: String
    /// `nil`: Der Server hatte den Alarm noch nicht bestätigt; dann wird nachgeschlagen.
    let incidentId: String?
    let requestedAt: Date

    func isExpired(now: Date) -> Bool { now.timeIntervalSince(requestedAt) >= SOSActiveRecord.lifetime }
}

enum SOSStore {
    private static let activeKey = "rideverse.sos.active"
    private static let stopKey = "rideverse.sos.stop"

    static var active: SOSActiveRecord? {
        get { read(activeKey) }
        set { write(newValue, activeKey) }
    }

    static var stop: SOSStopRecord? {
        get { read(stopKey) }
        set { write(newValue, stopKey) }
    }

    private static func read<Value: Decodable>(_ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private static func write<Value: Encodable>(_ value: Value?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }
}
