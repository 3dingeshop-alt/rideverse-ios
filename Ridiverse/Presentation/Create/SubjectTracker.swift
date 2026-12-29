import AVFoundation
import SwiftUI

/// Motive, die iOS im Kinomodus erkennt (Personen, Tiere, angetippte Gegenstände). Meldet das fest verfolgte Motiv.
/// Eigenes Objekt, damit sich je Kamerabild nur der Rahmen neu zeichnet und nicht der ganze Kamerabildschirm.
final class SubjectTracker: NSObject, ObservableObject, AVCaptureMetadataOutputObjectsDelegate {
    struct Subject { let id: Int; let bounds: CGRect; let locked: Bool }

    /// Lage des verfolgten Motivs in den Koordinaten der Kamera.
    @Published private(set) var locked: CGRect?
    private var found: [Subject] = []

    func clear() {
        found = []
        if locked != nil { locked = nil }
    }

    /// Das kleinste Motiv an dieser Stelle, damit ein Gesicht vor dem ganzen Körper gewinnt.
    func subject(at point: CGPoint) -> Subject? {
        found.filter { $0.bounds.contains(point) }.min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard #available(iOS 26.0, *) else { return }
        found = metadataObjects.filter { $0.objectID >= 0 }.map { Subject(id: $0.objectID, bounds: $0.bounds, locked: $0.cinematicVideoFocusMode == .strong) }
        let next = found.first { $0.locked }?.bounds
        if next != locked { locked = next }
    }
}

/// Rahmen, der mit dem verfolgten Motiv mitläuft.
struct SubjectFrame: View {
    @ObservedObject var subjects: SubjectTracker
    let link: CameraPreviewLink

    var body: some View {
        if let bounds = subjects.locked, let rect = link.rect(of: bounds) {
            RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous)
                .stroke(AppColor.pulse, lineWidth: 2)
                .shadow(color: .black.opacity(0.4), radius: 2)
                .frame(width: max(44, rect.width), height: max(44, rect.height))
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct SubjectHint: View {
    @ObservedObject var subjects: SubjectTracker

    var body: some View {
        Text(subjects.locked == nil
            ? featureText("Tippe an, was scharf bleiben soll", "Tap what should stay sharp")
            : featureText("Bleibt scharf · noch mal antippen zum Lösen", "Stays sharp · tap again to release"))
    }
}
