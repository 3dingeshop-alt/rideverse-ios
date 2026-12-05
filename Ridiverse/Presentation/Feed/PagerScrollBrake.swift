import SwiftUI
import UIKit

/// Bremst sehr schnelles Weiterwischen im Video-Feed (auch abwechselnd mit zwei Fingern):
/// nur ein Finger scrollt, und nach jedem Wisch ist kurz Pause, bis das nächste Video eingerastet ist.
struct PagerScrollBrake: UIViewRepresentable {
    func makeUIView(context: Context) -> BrakeView { BrakeView() }
    func updateUIView(_ view: BrakeView, context: Context) {}

    /// Unsichtbare Ansicht im Scrollinhalt, die den umgebenden `UIScrollView` findet.
    final class BrakeView: UIView {
        private static let pause: TimeInterval = 0.45
        private weak var scrollView: UIScrollView?
        private var startOffset: CGFloat = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, scrollView == nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let found = parent as? UIScrollView else { return }
            scrollView = found
            found.panGestureRecognizer.maximumNumberOfTouches = 1
            found.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard let scrollView else { return }
            switch pan.state {
            case .began:
                startOffset = scrollView.contentOffset.y
                // Zügig einrasten (die Sperre danach bleibt). Bei jedem Wisch gesetzt, weil SwiftUI den Wert ändern kann.
                scrollView.decelerationRate = .fast
            case .ended:
                // Kleines Zurückfedern ohne Seitenwechsel wird nicht gebremst.
                let moved = abs(scrollView.contentOffset.y - startOffset) > 40 || abs(pan.velocity(in: scrollView).y) > 300
                guard moved else { return }
                scrollView.isUserInteractionEnabled = false
                // Stark gehalten, damit die Sperre auch beim Verlassen des Feeds sicher wieder aufgehoben wird.
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause) { scrollView.isUserInteractionEnabled = true }
            default:
                break
            }
        }
    }
}

/// Rastet seitenweise ein und geht je Wisch höchstens eine Seite weiter, egal wie viel Schwung er hat.
@available(iOS 17.0, *)
struct OnePagePaging: ScrollTargetBehavior {
    let pageHeight: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard pageHeight > 0 else { return }
        let start = (context.originalTarget.rect.minY / pageHeight).rounded()
        let wanted = target.rect.minY / pageHeight
        let step: CGFloat = wanted - start > 0.15 ? 1 : (start - wanted > 0.15 ? -1 : 0)
        target.rect.origin.y = max(0, (start + step) * pageHeight)
    }
}
