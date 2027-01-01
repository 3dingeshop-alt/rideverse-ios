import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import Vision

/// „Unschärfe“: Alles wird weichgezeichnet außer dem angetippten Objekt, und die Kamera folgt ihm. Das Objekt wird je Bild
/// freigestellt (Vision, ab iOS 17); findet iOS dort keins, bleibt ein runder Bereich um die Stelle scharf.
/// Außer `display` alles nur auf der Bilder-Warteschlange der Kamera.
final class SubjectBlur {
    /// Zeigt die fertigen Bilder; liegt über der normalen Vorschau.
    let display: AVSampleBufferDisplayLayer = {
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspectFill
        return layer
    }()
    /// Verfolgte Stelle im Bild, 0 bis 1, Ursprung oben links.
    var target = CGPoint(x: 0.5, y: 0.5) { didSet { mask = nil; frame = 0 } }
    /// Stärke der Unschärfe (Gauß-Sigma), über den Regler in der Kamera einstellbar.
    var strength: Double = 22
    /// Bekommt einmalig das nächste fertige Bild (Foto).
    var photo: ((CGImage) -> Void)?

    private let context = CIContext(options: [.cacheIntermediates: false])
    private var pool: CVPixelBufferPool?
    private var poolSize = CGSize.zero
    private var mask: CIImage?
    private var frame = 0

    func render(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let pixels = CMSampleBufferGetImageBuffer(sample) else { return nil }
        let image = CIImage(cvPixelBuffer: pixels)
        let size = image.extent.size
        // Freistellen kostet Rechenzeit (und Wärme), deshalb nur jedes dritte Bild.
        if frame % 3 == 0 { updateMask(pixels) }
        frame += 1

        let soft = image.clampedToExtent().applyingGaussianBlur(sigma: strength).cropped(to: image.extent)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = soft
        blend.maskImage = mask ?? spot(size)
        guard let result = blend.outputImage, let buffer = makeBuffer(size) else { return nil }
        context.render(result, to: buffer)

        if let photo, let still = context.createCGImage(result, from: image.extent) {
            self.photo = nil
            photo(still)
        }
        var timing = CMSampleTimingInfo()
        CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing)
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return nil }
        var output: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &output)
        if let output { show(output) }
        return output
    }

    private func show(_ sample: CMSampleBuffer) {
        if let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if display.status == .failed { display.flush() }
        display.enqueue(sample)
    }

    private func makeBuffer(_ size: CGSize) -> CVPixelBuffer? {
        if pool == nil || poolSize != size {
            let attributes: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                                               kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height),
                                               kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()]
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
            poolSize = size
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    /// Weicher Kreis um die verfolgte Stelle. Core Image zählt von unten.
    private func spot(_ size: CGSize) -> CIImage {
        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: target.x * size.width, y: (1 - target.y) * size.height)
        gradient.radius0 = Float(size.width * 0.18)
        gradient.radius1 = Float(size.width * 0.3)
        gradient.color0 = .white
        gradient.color1 = .black
        return (gradient.outputImage ?? CIImage.black).cropped(to: CGRect(origin: .zero, size: size))
    }

    private func updateMask(_ pixels: CVPixelBuffer) {
        guard #available(iOS 17.0, *) else { return }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, options: [:])
        guard (try? handler.perform([request])) != nil, let found = request.results?.first,
              let hit = nearest(in: found.instanceMask),
              let scaled = try? found.generateScaledMaskForImage(forInstances: IndexSet(integer: hit.label), from: handler)
        else { mask = nil; return }
        // Dem Objekt folgen, ohne die Maske gleich wieder zu verwerfen.
        let next = CIImage(cvPixelBuffer: scaled)
        let count = frame
        target = hit.center
        frame = count
        mask = next
    }

    /// Objekt an der verfolgten Stelle (oder knapp daneben) und dessen Mitte.
    private func nearest(in buffer: CVPixelBuffer) -> (label: Int, center: CGPoint)? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        var best = 0.2 * 0.2
        var label = 0
        var sums: [Int: (x: Double, y: Double, n: Double)] = [:]
        for y in stride(from: 0, to: height, by: 4) {
            for x in stride(from: 0, to: width, by: 4) {
                let value = Int(base[y * row + x])
                guard value != 0 else { continue }
                let px = Double(x) / Double(width), py = Double(y) / Double(height)
                let sum = sums[value] ?? (0, 0, 0)
                sums[value] = (sum.x + px, sum.y + py, sum.n + 1)
                let dx = px - Double(target.x), dy = py - Double(target.y)
                if dx * dx + dy * dy < best { best = dx * dx + dy * dy; label = value }
            }
        }
        guard label != 0, let sum = sums[label] else { return nil }
        return (label, CGPoint(x: sum.x / sum.n, y: sum.y / sum.n))
    }
}

/// Die weichgezeichnete Vorschau. Tippen geht durch auf die normale Vorschau darunter.
struct BlurPreview: UIViewRepresentable {
    let blur: SubjectBlur

    final class Host: UIView {
        var picture: CALayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            picture?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.isUserInteractionEnabled = false
        view.layer.addSublayer(blur.display)
        view.picture = blur.display
        return view
    }

    func updateUIView(_ uiView: Host, context: Context) {}
}
