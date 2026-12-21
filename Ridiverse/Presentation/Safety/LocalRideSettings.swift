import Foundation
import FirebaseAuth

/// Normal rides and learning remain on the device, scoped to the signed-in account.
@MainActor enum LocalRideSettings {
    private static var prefix: String { "local-rides-\(Auth.auth().currentUser?.uid ?? "guest")-" }
    private static var store: UserDefaults { .standard }
    static func cache(_ state: [String: Any]) {
        guard !state.isEmpty else { return }
        store.set(state.featureBool("enabled") && state.featureBool("profileReady"), forKey:prefix+"ready")
        store.set(state.featureBool("enabled") && state.featureBool("profileReady") && state.featureBool("consentAccepted") && state.featureRows("contacts").contains{$0.featureString("status")=="CONFIRMED"},forKey:prefix+"manualReady")
        store.set(state.featureBool("fallDetectionEnabled") && state.featureBool("fallDetectionOptIn"), forKey:prefix+"fall")
        store.set(state.featureBool("fallDetectionOptIn"), forKey:prefix+"fallOptIn")
        store.set(state.featureBool("autoOptIn"), forKey:prefix+"legacyAuto")
        store.set(state.featureRecord("learning").featureNumber("count"), forKey:prefix+"legacyCount")
        store.set(state.featureRecord("learning").featureNumber("averageSpeedMps"), forKey:prefix+"legacyAverage")
    }
    static var fallAllowed: Bool { AppSwitches.sosEnabled && AppSwitches.locationEnabled && store.bool(forKey:prefix+"ready") && store.bool(forKey:prefix+"fall") }
    static var manualReady:Bool {AppSwitches.sosEnabled && store.bool(forKey:prefix+"manualReady")}
    static var fallOptIn: Bool { store.bool(forKey:prefix+"fallOptIn") }
    static var autoOptIn: Bool { store.object(forKey:prefix+"auto") as? Bool ?? store.bool(forKey:prefix+"legacyAuto") }
    static func setAuto(_ value: Bool) { store.set(value,forKey:prefix+"auto") }
    static var count: Int { max(store.integer(forKey:prefix+"count"),store.integer(forKey:prefix+"legacyCount")) }
    static var average: Double { store.object(forKey:prefix+"average") as? Double ?? store.double(forKey:prefix+"legacyAverage") }
    static func learn(seconds: Double, meters: Double) {
        guard seconds.isFinite, meters.isFinite, seconds >= 60, meters >= 500 else { return }
        let count=min(100,max(0,store.integer(forKey:prefix+"count")))
        let speed=min(70,max(0,meters/seconds))
        let average=(store.double(forKey:prefix+"average")*Double(count)+speed)/Double(count+1)
        store.set(min(100,count+1),forKey:prefix+"count");store.set(average,forKey:prefix+"average")
    }
}
