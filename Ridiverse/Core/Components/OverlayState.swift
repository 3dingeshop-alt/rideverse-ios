import Combine
import Foundation

/// Liegt etwas über der App (SOS-Alarm, Countdown, Fenster aus einer Mitteilung)? Dann pausieren die Videos.
@MainActor final class OverlayState: ObservableObject {
    static let shared = OverlayState()
    @Published private(set) var covered = false

    private init() {
        Publishers.CombineLatest(
            Publishers.CombineLatest3(ReceivedSafetyRouter.shared.$incidentId, RideSafetyMonitor.shared.$countdownEndsAt, SafetyContactRouter.shared.$presented),
            Publishers.CombineLatest(ClubLinkRouter.shared.$clubId, ClubChatPushRouter.shared.$clubId))
            .map { safety, clubs in safety.0 != nil || safety.1 != nil || safety.2 || clubs.0 != nil || clubs.1 != nil }
            .removeDuplicates()
            .assign(to: &$covered)
    }
}
