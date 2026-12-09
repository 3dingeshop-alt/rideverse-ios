import UIKit

/// Tatsächlicher oberer Sicherheitsabstand des Geräts (Dynamic Island/Notch/Statusleiste) direkt vom Key-Window,
/// zuverlässiger als `GeometryReader`s `safeAreaInsets` in verschachtelten Präsentationen (z. B. `fullScreenCover`).
enum DeviceSafeArea {
    static var top: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }?.safeAreaInsets.top ?? 47
    }
}
