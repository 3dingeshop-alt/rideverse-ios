import Foundation

@main struct Checks {
    static func main() {
        // Jeder Wechsel braucht ein Video, auch zurück zu einer früheren Animation.
        precondition(EffectAdPolicy.needsAd("glow", active: ""))
        precondition(EffectAdPolicy.needsAd("lightning", active: "glow"))
        precondition(EffectAdPolicy.needsAd("glow", active: "lightning"))
        // Ablegen und erneutes Antippen der getragenen Animation nicht.
        precondition(!EffectAdPolicy.needsAd("", active: "glow"))
        precondition(!EffectAdPolicy.needsAd("glow", active: "glow"))
        print("Effect ad policy checks passed")
    }
}
