import Foundation

/// Heuristics, not a guaranteed crash detector. Kept behaviorally identical to Android `RideDetection`.
/// A jolt alone never triggers. Within one rolling window (`window`) all of these must agree:
/// sustained travel before (`travelSeconds`), an impact, an abrupt stop right after it (`stopWindow`),
/// no further travel, and `stillSeconds` of continuous fresh stillness samples.
struct RideRecognition {
    private var movementSince: TimeInterval?
    private var travelSince: TimeInterval?
    private var recentMotion: TimeInterval = 0
    private var lastMotion: TimeInterval = 0
    private var previousG = 1.0
    private var latestG = 1.0
    private var freeFall: TimeInterval?
    private var impact: TimeInterval?
    private var stillSince: TimeInterval?
    // Ruhe mit Toleranz: kurze, kleine Ausschläge (laufender Motor, Atmung) unterbrechen sie nicht. Zählt nur mit `strongEvidence`.
    private var calmSince: TimeInterval?
    private var disturbedSince: TimeInterval?
    // Zuletzt erfüllte Fahrtbedingung; nach einem kurzen Halt (Ampel, Tunnel) beginnt die Anlaufzeit nicht neu.
    private var travelReadyAt: TimeInterval?
    private var lastSpeed = 0.0
    private var lastSpeedAt: TimeInterval = 0
    private var stoppedAfterImpact = false
    private var reported = false
    private var reportedAt: TimeInterval?
    // Lage des Geräts (Einheitsvektor). Ein Schlagloch ändert die Lage eines montierten Handys nicht, ein echter Sturz fast immer.
    // Fehlt der Vektor (NaN), wird dieses Merkmal nicht verlangt. Verhalten identisch zu Android.
    private var calm: (Double, Double, Double)?
    private var before: (Double, Double, Double)?
    // Größte Lageänderung seit dem Aufprall; einmal erreicht, bleibt sie erreicht (wie Android `maxOrientation`).
    private var maxOrientation: Double?
    private var impactPeak = 0.0
    private var lastMatch: TimeInterval = 0
    // Nur für die Diagnose (Sturztest), ohne Einfluss auf die Erkennung.
    private var sessionPeak = 0.0
    private var reportedImpactPeak = 0.0
    private var reportedOrientation: Double?

    static let impactG = 3.5
    static let impactAfterFreeFallG = 3.0
    static let hardImpactG = 6.0
    static let stillSeconds = 8.0
    static let orientationChangeDegrees = 30.0
    static let travelSpeed = 3.0
    static let stopSpeed = 2.0
    /// So lange muss vor dem Aufprall durchgehend gefahren worden sein (über `travelSpeed`).
    static let travelSeconds = 20.0
    /// Abrupter Stopp: spätestens so lange nach dem Aufprall muss die Geschwindigkeit unter `stopSpeed` liegen.
    static let stopWindow = 6.0
    /// Nach einem sehr harten Aufprall (≥ `hardImpactG`, z. B. Handy vom Fahrzeug geschleudert) darf der Stopp später gemeldet werden:
    /// Die GPS-Geschwindigkeit hinkt dann oft mehrere Sekunden hinterher, obwohl das Gerät längst liegt.
    static let hardStopWindow = 12.0
    /// Gleitendes Fenster: Aufprall, Stopp und Ruhe müssen innerhalb dieser Zeit zusammenkommen.
    static let window = 60.0
    /// Nach einem Halt bis zu dieser Dauer gilt die Fahrt sofort wieder als erkannt.
    static let travelMemory = 120.0
    /// Ruhe mit Toleranz: Ausschläge bis `calmBand` und bis `calmGap` Sekunden am Stück sind erlaubt, dafür muss sie länger dauern.
    static let calmSeconds = 12.0
    static let calmBand = 0.5
    static let calmGap = 1.5
    /// Kein brauchbares GPS nach dem Aufprall (Handy liegt verdeckt oder meldet im Stand keine Geschwindigkeit):
    /// Dann zählen ein starker Hinweis (Lage geändert oder sehr harter Aufprall) und längere, strenge Ruhe.
    static let blindAfter = 10.0
    static let blindStillSeconds = 15.0

    /// Lesende Momentaufnahme für den Sturztest – identisch zu Android `RideDetection.Diagnostics`.
    struct Diagnostics {
        let currentG: Double
        let sessionPeakG: Double
        let impactDetected: Bool
        let impactPeakG: Double
        let stoppedAfterImpact: Bool
        let stillSeconds: Double
        let orientationChangeDegrees: Double?
        let alreadyReported: Bool
    }

    func diagnostics(at: TimeInterval) -> Diagnostics {
        Diagnostics(
            currentG: latestG,
            sessionPeakG: sessionPeak,
            impactDetected: impact != nil || reported,
            impactPeakG: impact != nil ? impactPeak : reportedImpactPeak,
            stoppedAfterImpact: stoppedAfterImpact || reported,
            stillSeconds: impact != nil ? (stillSince.map { at - $0 } ?? 0) : (reported ? Self.stillSeconds : 0),
            orientationChangeDegrees: impact != nil ? orientationDegrees() : reportedOrientation,
            alreadyReported: reported
        )
    }

    /// Lesend: Wäre ein Aufprall jetzt als „während der Fahrt“ gewertet? Wie Android `travelReady`.
    func travelReady(at: TimeInterval) -> Bool {
        travelSince.map { at - $0 >= Self.travelSeconds } == true && at - lastSpeedAt >= 0 && at - lastSpeedAt <= 10 && lastSpeed > Self.travelSpeed
    }

    /// Verwirft den laufenden Verdacht (Fahrt ging weiter, kein abrupter Stopp oder Fenster abgelaufen).
    private mutating func clearCandidate() { impact = nil; stillSince = nil; calmSince = nil; disturbedSince = nil; stoppedAfterImpact = false }

    private func orientationDegrees() -> Double? {
        before == nil ? nil : maxOrientation
    }

    mutating func motion(at: TimeInterval, g: Double, ux: Double = .nan, uy: Double = .nan, uz: Double = .nan) {
        guard at.isFinite, at > lastMotion, g.isFinite, g >= 0 else { return }
        // Das Betriebssystem kann Sensordaten gebündelt liefern; Lücken bis 2 s sind keine Bewegung.
        if at - lastMotion > 2 { stillSince = nil; calmSince = nil; disturbedSince = nil }
        lastMotion = at; latestG = g
        if g > sessionPeak { sessionPeak = g }
        let vectorKnown = ux.isFinite && uy.isFinite && uz.isFinite
        if impact == nil, vectorKnown, abs(g - 1) < 0.12 { calm = (ux, uy, uz) }
        if abs(g - previousG) > 0.12 { recentMotion = at }
        previousG = g
        if g < 0.4 { freeFall = at }
        let freshTravel = travelReady(at: at)
        let airborne = freeFall.map { at - $0 >= 0 && at - $0 <= 3 } == true
        let cooldownEnded = reportedAt.map { at - $0 >= 120 } ?? true
        if impact == nil, freshTravel, (g >= 3.5 || (g >= 3 && airborne)), cooldownEnded {
            impact = at; stillSince = nil; calmSince = nil; disturbedSince = nil; stoppedAfterImpact = false; reported = false
            impactPeak = g; before = calm; maxOrientation = nil
        }
        if let impact {
            if g > impactPeak { impactPeak = g }
            if at - impact > Self.window { clearCandidate() }
            else if abs(g - 1) < 0.12 {
                if stillSince == nil { stillSince = at }
                if calmSince == nil { calmSince = at }
                disturbedSince = nil
                if vectorKnown, let b = before {
                    let degrees = acos(max(-1, min(1, b.0 * ux + b.1 * uy + b.2 * uz))) * 180 / Double.pi
                    if degrees > (maxOrientation ?? -1) { maxOrientation = degrees }
                }
            }
            else {
                stillSince = nil
                if disturbedSince == nil { disturbedSince = at }
                if abs(g - 1) >= Self.calmBand || at - (disturbedSince ?? at) > Self.calmGap { calmSince = nil }
            }
        }
    }
    /// Echter Sturz = das Gerät lag nach dem Aufprall zeitweise anders (mind. 30°, größter Wert zählt) oder der Aufprall war sehr hart (≥ 6 g). Ohne Lagedaten nicht verlangt.
    private func orientationPlausible() -> Bool {
        guard let degrees = orientationDegrees() else { return true }
        if impactPeak >= Self.hardImpactG { return true }
        return degrees >= Self.orientationChangeDegrees
    }
    /// Starker Hinweis auf einen Sturz: nachweislich andere Lage oder sehr harter Aufprall. Fehlende Lagedaten zählen hier nicht.
    private func strongEvidence() -> Bool {
        impactPeak >= Self.hardImpactG || (orientationDegrees() ?? 0) >= Self.orientationChangeDegrees
    }
    mutating func fix(at: TimeInterval, speed: Double, accuracy: Double, learnedAverage: Double) -> Bool {
        guard at.isFinite, at > lastSpeedAt, speed.isFinite, speed >= 0, accuracy.isFinite, accuracy >= 0, accuracy <= 30 else {
            if movementSince != nil, at.isFinite, at - lastMatch <= 20, at > lastSpeedAt { return false }
            movementSince = nil; return false
        }
        if speed > 3 { if travelSince == nil || lastSpeed <= 3 || at - lastSpeedAt > 10 {
            let resumed = travelReadyAt.map { at - $0 >= 0 && at - $0 <= Self.travelMemory } == true
            travelSince = resumed ? at - Self.travelSeconds : at
        } }
        else { travelSince = nil }
        lastSpeed = speed; lastSpeedAt = at
        if travelReady(at: at) { travelReadyAt = at }
        if let impact, at >= impact {
            let sinceImpact = at - impact
            let stopWindow = impactPeak >= Self.hardImpactG ? Self.hardStopWindow : Self.stopWindow
            if sinceImpact <= stopWindow, speed < Self.stopSpeed {
                // Abrupter Stopp: kurz nach dem Aufprall steht das Fahrzeug.
                stoppedAfterImpact = true
            } else if sinceImpact > stopWindow, !stoppedAfterImpact || speed > Self.travelSpeed {
                // Kein Stopp im Zeitfenster (Schlagloch, normales Ausrollen) oder danach wieder Fahrt: kein Sturz.
                clearCandidate()
            }
        }
        guard learnedAverage.isFinite, learnedAverage >= 1, speed >= max(2, learnedAverage * 0.6), speed <= min(55, learnedAverage * 1.4), at - recentMotion >= 0, at - recentMotion <= 30, at - lastMotion >= 0, at - lastMotion <= 2, latestG >= 0.5, latestG <= 2 else {
            // Kurze Unterbrechung (Ampel, Kreuzung) bis 20 s setzt die Erkennung nicht zurück, zählt aber nicht mit.
            if movementSince != nil, at - lastMatch <= 20 { return false }
            movementSince = nil; return false
        }
        lastMatch = at
        if movementSince == nil { movementSince = at }
        return at - (movementSince ?? at) >= 180
    }
    mutating func possibleFall(at: TimeInterval) -> Bool {
        guard at.isFinite, !reported, let impact, at - impact >= 0, at - impact <= Self.window,
              at - lastMotion >= 0, at - lastMotion <= 2, at - lastSpeedAt >= 0 else { return false }
        let still = stillSince.map { at - $0 } ?? 0, calmFor = calmSince.map { at - $0 } ?? 0
        let confirmed: Bool
        if at - lastSpeedAt <= Self.blindAfter {
            confirmed = stoppedAfterImpact && lastSpeed < Self.stopSpeed &&
                ((still >= Self.stillSeconds && orientationPlausible()) || (calmFor >= Self.calmSeconds && strongEvidence()))
        } else {
            // Ein gültiger Messwert mit weiterer Fahrt hätte den Verdacht in `fix` bereits verworfen.
            confirmed = (!stoppedAfterImpact || lastSpeed < Self.stopSpeed) && still >= Self.blindStillSeconds && strongEvidence()
        }
        guard confirmed else { return false }
        reportedImpactPeak = impactPeak; reportedOrientation = orientationDegrees()
        reported = true; reportedAt = at; clearCandidate()
        return true
    }
}
