import ActivityKit
import AppIntents
import Foundation

/// Live-Aktivität für den SOS-Countdown (Sperrbildschirm / Dynamic Island). Nur lokaler Zustand, keine Koordinaten.
@available(iOS 16.2, *)
struct SOSActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date
        var isFall: Bool
    }
}

/// Brücke zwischen dem Abbrechen-Knopf der Live-Aktivität und der App. Die App setzt `handler` beim Start;
/// der Knopf wird im App-Prozess ausgeführt und löst dasselbe Abbrechen aus wie „Mir geht’s gut“ in der App.
@MainActor enum SOSCancelBridge {
    static var handler: (@MainActor () async -> Void)?
    static func run() async { await handler?() }
}

@available(iOS 17.0, *)
struct SOSCancelIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mir geht’s gut"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await SOSCancelBridge.run()
        return .result()
    }
}
