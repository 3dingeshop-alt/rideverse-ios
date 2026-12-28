import SwiftUI
import UIKit
import CoreImage
import ImageIO

/// Text oder Sticker auf dem Video bzw. Foto. `position` ist der Mittelpunkt, 0…1 von links oben.
struct CreateOverlay: Identifiable, Equatable {
    let id = UUID()
    var text = ""
    var position = CGPoint(x: 0.5, y: 0.4)
    /// Text: Schriftgröße, Sticker: Breite – jeweils im Verhältnis zur Bildbreite (Vorschau und Ergebnis gleich).
    var scale: CGFloat = 0.07
    var rotation: Double = 0
    /// Einzelbilder eines Stickers (leer bei Text).
    var frames: [CGImage] = []
    var duration: Double = 0
    var preview: UIImage?
    var color = OverlayTextColor.white
    /// Text mit farbigem Kasten statt Schatten.
    var boxed = false
    /// Sichtbar von … bis (Sekunden im fertigen Video); ohne Ende bis zum Schluss.
    var start: Double = 0
    var end: Double?

    func isVisible(at time: Double) -> Bool { time >= start && time < (end ?? .greatestFiniteMagnitude) }

    /// Höhe geteilt durch Breite.
    var aspect: CGFloat {
        guard let first = frames.first, first.width > 0 else { return 1 }
        return CGFloat(first.height) / CGFloat(first.width)
    }

    static func == (left: CreateOverlay, right: CreateOverlay) -> Bool {
        left.id == right.id && left.text == right.text && left.position == right.position && left.scale == right.scale && left.rotation == right.rotation
            && left.color == right.color && left.boxed == right.boxed && left.start == right.start && left.end == right.end
    }

    static func label(_ value: String) -> CreateOverlay { CreateOverlay(text: value) }

    static func sticker(_ data: Data) -> CreateOverlay? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let step = max(1, Int(ceil(Double(count) / 40)))
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 320, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        var frames: [CGImage] = []
        var duration = 0.0
        for index in 0..<count {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            duration += max(0.02, (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1)
            if index % step == 0, let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) { frames.append(image) }
        }
        guard let first = frames.first else { return nil }
        let images = frames.map { UIImage(cgImage: $0) }
        var overlay = CreateOverlay()
        overlay.scale = 0.35
        overlay.position = CGPoint(x: 0.5, y: 0.55)
        overlay.frames = frames
        overlay.duration = duration
        overlay.preview = frames.count > 1 ? UIImage.animatedImage(with: images, duration: duration) : UIImage(cgImage: first)
        return overlay
    }
}

/// Zeichnet Texte, Sticker und Filter ins Foto. Videos übernimmt `StudioExport`.
enum OverlayRenderer {
    /// Verkleinert ein Foto auf höchstens 1600 Pixel (ohne Standortdaten).
    static func jpeg(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 1600 else { return image.jpegData(compressionQuality: 0.85) }
        let scale = 1600 / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.85)
    }

    static func photo(_ data: Data, overlays: [CreateOverlay], filter: VideoFilter, strength: Double = 1) -> Data? {
        guard var image = UIImage(data: data) else { return nil }
        if filter != .none, let normalized = normalized(image).cgImage {
            let filtered = filter.apply(CIImage(cgImage: normalized), strength: strength)
            if let result = CIContext().createCGImage(filtered, from: CIImage(cgImage: normalized).extent) { image = UIImage(cgImage: result) }
        }
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
            for overlay in overlays {
                let center = CGPoint(x: overlay.position.x * size.width, y: overlay.position.y * size.height)
                guard let context = UIGraphicsGetCurrentContext() else { continue }
                context.saveGState()
                context.translateBy(x: center.x, y: center.y)
                context.rotate(by: overlay.rotation)
                if let first = overlay.frames.first {
                    let width = size.width * overlay.scale
                    UIImage(cgImage: first).draw(in: CGRect(x: -width / 2, y: -width * overlay.aspect / 2, width: width, height: width * overlay.aspect))
                } else {
                    let stamp = TextStamp.image(overlay, canvasWidth: size.width)
                    stamp.draw(in: CGRect(x: -stamp.size.width / 2, y: -stamp.size.height / 2, width: stamp.size.width, height: stamp.size.height))
                }
                context.restoreGState()
            }
        }
        return result.jpegData(compressionQuality: 0.85)
    }

    private static func normalized(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
    }
}
