import ActivityKit
import Foundation
import UIKit

/// Live-Aktivität für den SOS-Countdown. Wird nur aus dem Vordergrund gestartet (ActivityKit-Vorgabe);
/// die Entscheidung über den Alarm bleibt beim Server, die Aktivität zeigt nur den lokalen Countdown.
@MainActor enum SOSLiveActivity {
    /// Gleicht die Aktivität mit dem Countdown ab: Ende gesetzt = anzeigen, nil = beenden.
    static func sync(endsAt: Date?, isFall: Bool) {
        guard #available(iOS 16.2, *) else { return }
        let running = Activity<SOSActivityAttributes>.activities
        guard let endsAt, endsAt > Date() else {
            if !running.isEmpty { Task { for activity in running { await activity.end(nil, dismissalPolicy: .immediate) } } }
            return
        }
        let state = SOSActivityAttributes.ContentState(endsAt: endsAt, isFall: isFall)
        let content = ActivityContent(state: state, staleDate: endsAt.addingTimeInterval(5))
        if let activity = running.first { Task { await activity.update(content) }; return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? Activity.request(attributes: SOSActivityAttributes(), content: content, pushType: nil)
    }
}
