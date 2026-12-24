import SwiftUI
import UIKit

/// Schnellaktionen beim langen Druck auf das App-Symbol. Spiegel für Android: App-Shortcuts.
/// SOS öffnet nur den SOS-Bildschirm und löst nie selbst etwas aus.
enum QuickAction: String, CaseIterable, Identifiable {
    var id: String { rawValue }

    case sos, camera, navi, fuel

    private static let prefix = "com.scootverse.app.quick."

    @MainActor init?(_ item: UIApplicationShortcutItem) {
        guard item.type.hasPrefix(Self.prefix) else { return nil }
        self.init(rawValue: String(item.type.dropFirst(Self.prefix.count)))
    }

    private var title: String {
        switch self {
        case .sos: return "SOS"
        case .camera: return featureText("Kamera", "Camera")
        case .navi: return "Navi"
        case .fuel: return featureText("Tanken", "Fuel")
        }
    }

    private var symbol: String {
        switch self {
        case .sos: return "exclamationmark.octagon.fill"
        case .camera: return "camera.fill"
        case .navi: return "arrow.triangle.turn.up.right.diamond.fill"
        case .fuel: return "fuelpump.fill"
        }
    }

    /// Zur Laufzeit gesetzt, damit die Sprachwahl in der App gilt.
    @MainActor static var items: [UIApplicationShortcutItem] {
        allCases.map {
            UIApplicationShortcutItem(type: prefix + $0.rawValue, localizedTitle: $0.title, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: $0.symbol), userInfo: nil)
        }
    }
}

/// Hält die gewählte Aktion, bis die Oberfläche bereit ist (Kaltstart, Anmeldung).
@MainActor final class QuickActionRouter: ObservableObject {
    static let shared = QuickActionRouter()
    @Published var pending: QuickAction?

    @discardableResult func receive(_ item: UIApplicationShortcutItem) -> Bool {
        guard let action = QuickAction(item) else { return false }
        pending = action
        return true
    }
}

/// Nimmt Schnellaktionen an, wenn die App schon läuft. Das Fenster selbst verwaltet weiter SwiftUI.
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(QuickActionRouter.shared.receive(shortcutItem))
    }
}

/// Führt die Aktion in `RootView` aus.
struct QuickActionHandling: ViewModifier {
    let sessionKnown: Bool
    let signedIn: Bool
    /// Pflicht-Zustimmung, Pflicht-Update oder Sperre: warten.
    let blocked: Bool
    /// Läuft ein SOS-Countdown, wird nichts darübergelegt.
    let alarmActive: Bool
    let openSOS: () -> Void
    let openTab: (AppTab) -> Void
    @ObservedObject private var router = QuickActionRouter.shared
    @State private var sheet: QuickAction?

    private var trigger: String { "\(router.pending?.rawValue ?? "")|\(sessionKnown)|\(signedIn)|\(blocked)" }

    func body(content: Content) -> some View {
        content
            .task(id: trigger) { handle() }
            .sheet(item: $sheet) { action in
                NavigationStack {
                    Group {
                        if action == .navi { NaviView() } else { FuelStationsView() }
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { sheet = nil } } }
                }
            }
    }

    @MainActor private func handle() {
        guard let action = router.pending, sessionKnown else { return }
        guard signedIn else { router.pending = nil; return }
        if action != .sos && blocked { return }
        router.pending = nil
        if action != .sos && alarmActive { return }
        switch action {
        case .sos: openSOS()
        case .navi, .fuel: sheet = action
        case .camera:
            openTab(.feed)
            CreateRequest.shared.pending = true
        }
    }
}
