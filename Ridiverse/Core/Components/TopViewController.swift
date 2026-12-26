import UIKit

/// Oberster sichtbarer Bildschirm, z. B. für die Anmeldung mit Apple oder Google.
@MainActor
enum TopViewController {
    static func current() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
