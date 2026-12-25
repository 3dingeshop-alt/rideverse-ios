import Foundation

@main struct Checks {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func needs(_ effect: String, active: String = "", until: Date? = nil) -> Bool {
            EffectAdPolicy.needsAd(effect, active: active, unlockedUntil: until, now: now)
        }
        // Freie Animationen und „Keine“ brauchen nie ein Video.
        precondition(!needs("glow") && !needs("") && !needs("newyear2627"))
        precondition(needs("lightning"))
        // Wer sie schon trägt, behält sie.
        precondition(!needs("lightning", active: "lightning"))
        // Sieben Tage frei, danach wieder ein Video.
        let end = EffectAdPolicy.unlockEnd(from: now)
        precondition(end.timeIntervalSince(now) == 7 * 86_400)
        precondition(!needs("lightning", until: end))
        precondition(needs("lightning", until: now) && needs("lightning", until: now.addingTimeInterval(-1)))
        print("Effect ad policy checks passed")
    }
}
