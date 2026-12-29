import SwiftUI
import AVFoundation

/// Rechnet Bildschirmpunkte in Kamerapunkte um; nur die Vorschau kennt Drehung und Ausschnitt.
final class CameraPreviewLink {
    fileprivate weak var layer: AVCaptureVideoPreviewLayer?

    func rect(of bounds: CGRect) -> CGRect? { layer?.layerRectConverted(fromMetadataOutputRect: bounds) }

    func points(at point: CGPoint) -> (device: CGPoint, metadata: CGPoint)? {
        guard let layer else { return nil }
        return (layer.captureDevicePointConverted(fromLayerPoint: point),
                layer.metadataOutputRectConverted(fromLayerRect: CGRect(origin: point, size: .zero)).origin)
    }
}

/// Live-Bild der Kamera (füllt die Fläche).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let link: CameraPreviewLink

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        link.layer = view.previewLayer
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// Rahmen an der angetippten Stelle mit Helligkeitsanzeige.
struct FocusMark: View {
    let exposure: Float
    @State private var settled = false

    var body: some View {
        RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous)
            .stroke(AppColor.pulse, lineWidth: 1.5)
            .frame(width: 76, height: 76)
            .overlay(alignment: .trailing) {
                Image(systemName: "sun.max.fill").font(.footnote).foregroundColor(AppColor.pulse)
                    .offset(x: 24, y: CGFloat(-exposure) * 18)
            }
            .shadow(color: .black.opacity(0.4), radius: 2)
            .scaleEffect(settled ? 1 : 1.35)
            .onAppear { withAnimation(.easeOut(duration: 0.18)) { settled = true } }
            .allowsHitTesting(false)
    }
}
