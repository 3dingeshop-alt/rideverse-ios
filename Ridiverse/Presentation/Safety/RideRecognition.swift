import Foundation

/// Conservative heuristics only. Activation is gated by physical-device review.
struct RideRecognition {
    private var movementSince: TimeInterval?
    private var recentMotion: TimeInterval = 0
    private var previousG = 1.0
    private var latestG = 1.0
    private var freeFall: TimeInterval?
    private var impact: TimeInterval?
    private var stillSince: TimeInterval?
    private var lastSpeed = 0.0
    private var lastSpeedAt: TimeInterval = 0
    private var reported = false
    mutating func motion(at: TimeInterval, g: Double) {
        guard g.isFinite, g >= 0 else { return }
        latestG = g
        if abs(g - previousG) > 0.12 { recentMotion = at }
        previousG = g
        if g < 0.4 { freeFall = at }
        if g > 3, let fall = freeFall, at - fall >= 0, at - fall <= 3, at - lastSpeedAt <= 10, lastSpeed > 3 { impact = at; stillSince = nil; reported = false }
        if let impact {
            if abs(g - 1) < 0.12 { if stillSince == nil { stillSince = at } } else { stillSince = nil }
            if at - impact > 60 { self.impact = nil; stillSince = nil }
        }
    }
    mutating func fix(at: TimeInterval, speed: Double, accuracy: Double, learnedAverage: Double) -> Bool {
        guard speed.isFinite, speed >= 0, accuracy >= 0, accuracy <= 30 else { movementSince = nil; return false }
        lastSpeed = speed; lastSpeedAt = at
        guard learnedAverage >= 1, speed >= max(2, learnedAverage * 0.6), speed <= min(55, learnedAverage * 1.4), at - recentMotion <= 30, latestG >= 0.5, latestG <= 2 else { movementSince = nil; return false }
        if movementSince == nil { movementSince = at }
        return at - (movementSince ?? at) >= 180
    }
    mutating func possibleFall(at: TimeInterval) -> Bool {
        guard !reported, impact != nil, let stillSince, at - stillSince >= 15, at - lastSpeedAt <= 10, lastSpeed < 2 else { return false }
        reported = true; return true
    }
}
