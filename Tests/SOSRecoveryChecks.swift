import Foundation

@main struct SOSRecoveryChecks {
    static func main() {
        // Störung oder Überlastung (403, 404, 429, 500, 503) und abgelaufene Anmeldung beenden ein SOS nicht.
        for code in [3, 4, 5, 7, 8, 13, 14, 16] { precondition(!SOSFailure.endsAlert(code: code), "Fehler \(code) darf das SOS nicht beenden") }
        precondition(SOSFailure.endsAlert(code: 9))
        precondition(SOSFailure.isServerTrouble(code: 7) && SOSFailure.isServerTrouble(code: 8))
        precondition(!SOSFailure.isServerTrouble(code: 4))
        for attempt in 0..<500 { let delay = SOSFailure.delay(afterAttempt: attempt); precondition(delay >= 2 && delay <= 20) }

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let record = SOSActiveRecord(uid: "a", startedAt: start, automatic: true, incidentId: nil)
        precondition(record.isCurrent(uid: "a", now: start.addingTimeInterval(300)))
        precondition(!record.isCurrent(uid: "b", now: start.addingTimeInterval(300)), "Fremdes Konto")
        precondition(!record.isCurrent(uid: nil, now: start.addingTimeInterval(300)), "Abgemeldet")
        precondition(!record.isCurrent(uid: "a", now: start.addingTimeInterval(7200)), "Abgelaufen")
        precondition(!record.isCurrent(uid: "a", now: start.addingTimeInterval(-5)), "Uhr verstellt")

        SOSStore.active = record
        precondition(SOSStore.active == record)
        SOSStore.active?.incidentId = "x"
        precondition(SOSStore.active?.incidentId == "x")
        SOSStore.active = nil
        precondition(SOSStore.active == nil)

        let stop = SOSStopRecord(uid: "a", incidentId: nil, requestedAt: start)
        SOSStore.stop = stop
        precondition(SOSStore.stop == stop)
        precondition(!stop.isExpired(now: start.addingTimeInterval(60)) && stop.isExpired(now: start.addingTimeInterval(7200)))
        SOSStore.stop = nil
        precondition(SOSStore.stop == nil)
        print("SOS-Ausfallsicherheit: alle Fälle bestanden")
    }
}
