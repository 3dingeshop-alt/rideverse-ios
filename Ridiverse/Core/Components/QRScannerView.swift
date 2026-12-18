import SwiftUI
import AVFoundation

/// Liest QR-Codes mit der Kamera und meldet den ersten Treffer.
struct QRScannerSheet: View {
    var hint: String
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if denied {
                    Text(featureText("Ohne Kamerazugriff geht das Scannen nicht. Erlaube die Kamera in den iPhone-Einstellungen.", "Scanning needs camera access. Allow the camera in iPhone settings."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center).padding(RVSpacing.xl)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    QRCameraView { value in onCode(value); dismiss() }.ignoresSafeArea()
                    Text(hint).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                        .padding(RVSpacing.l).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: RVRadius.m)).padding(RVSpacing.xl)
                }
            }
            .background(AppColor.background)
            .navigationTitle(featureText("QR-Code scannen", "Scan QR code")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } } }
            .task { denied = !(await AVCaptureDevice.requestAccess(for: .video)) }
        }
    }
}

private struct QRCameraView: UIViewRepresentable {
    var onCode: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        var onCode: ((String) -> Void)?
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let value = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            onCode?(value); onCode = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let session = context.coordinator.session
        context.coordinator.onCode = onCode
        if let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            if session.canAddOutput(output) {
                session.addOutput(output)
                output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
                output.metadataObjectTypes = [.qr]
            }
        }
        if let layer = view.layer as? AVCaptureVideoPreviewLayer {
            layer.session = session
            layer.videoGravity = .resizeAspectFill
        }
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}

    static func dismantleUIView(_ view: Preview, coordinator: Coordinator) {
        let session = coordinator.session
        DispatchQueue.global(qos: .utility).async { session.stopRunning() }
    }
}
