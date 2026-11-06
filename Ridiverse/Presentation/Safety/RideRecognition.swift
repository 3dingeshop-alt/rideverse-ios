import Foundation

/// Heuristics, not a guaranteed crash detector. Kept behaviorally aligned with Android.
/// A jolt alone never triggers: recent travel, an impact, a timely stop and fresh
/// continuous stillness samples must agree during a consciously enabled session.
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
    private var lastSpeed = 0.0
    private var lastSpeedAt: TimeInterval = 0
    private var stoppedAfterImpact = false
    private var reported = false
    private var reportedAt: TimeInterval?

    mutating func motion(at: TimeInterval, g: Double) {
        guard at.isFinite, at > lastMotion, g.isFinite, g >= 0 else { return }
        if at - lastMotion > 0.5 { stillSince = nil }
        lastMotion = at; latestG = g
        if abs(g - previousG) > 0.12 { recentMotion = at }
        previousG = g
        if g < 0.4 { freeFall = at }
        let freshTravel = travelSince.map { at - $0 >= 5 } == true && at - lastSpeedAt >= 0 && at - lastSpeedAt <= 10 && lastSpeed > 3
        let airborne = freeFall.map { at - $0 >= 0 && at - $0 <= 3 } == true
        let cooldownEnded = reportedAt.map { at - $0 >= 120 } ?? true
        if impact == nil, freshTravel, (g >= 3.5 || (g >= 3 && airborne)), cooldownEnded {
            impact = at; stillSince = nil; stoppedAfterImpact = false; reported = false
        }
        if let impact {
            if at - impact > 45 { self.impact = nil; stillSince = nil; stoppedAfterImpact = false }
            else if abs(g - 1) < 0.12 { if stillSince == nil { stillSince = at } }
            else { stillSince = nil }
        }
    }
    mutating func fix(at: TimeInterval, speed: Double, accuracy: Double, learnedAverage: Double) -> Bool {
        guard at.isFinite, at > lastSpeedAt, speed.isFinite, speed >= 0, accuracy.isFinite, accuracy >= 0, accuracy <= 30 else { movementSince = nil; return false }
        if speed > 3 { if travelSince == nil || lastSpeed <= 3 || at - lastSpeedAt > 10 { travelSince = at } }
        else { travelSince = nil }
        lastSpeed = speed; lastSpeedAt = at
        if let impact, at - impact >= 0, at - impact <= 20, speed < 2 { stoppedAfterImpact = true }
        guard learnedAverage.isFinite, learnedAverage >= 1, speed >= max(2, learnedAverage * 0.6), speed <= min(55, learnedAverage * 1.4), at - recentMotion >= 0, at - recentMotion <= 30, at - lastMotion >= 0, at - lastMotion <= 1, latestG >= 0.5, latestG <= 2 else { movementSince = nil; return false }
        if movementSince == nil { movementSince = at }
        return at - (movementSince ?? at) >= 180
    }
    mutating func possibleFall(at: TimeInterval) -> Bool {
        guard at.isFinite, !reported, let impact, stoppedAfterImpact, at - impact >= 0, at - impact <= 45,
              let stillSince, at - stillSince >= 15, at - lastMotion >= 0, at - lastMotion <= 1,
              at - lastSpeedAt >= 0, at - lastSpeedAt <= 10, lastSpeed < 2 else { return false }
        reported = true; reportedAt = at; self.impact = nil; self.stillSince = nil
        return true
    }
}
