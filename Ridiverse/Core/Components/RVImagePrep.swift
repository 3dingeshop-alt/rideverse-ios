import UIKit
import ImageIO

/// Fehler bei der Bildaufbereitung mit verständlichem Text (statt „NSURLErrorDomain -1016“).
enum RVImagePrepError: LocalizedError {
    case unreadable, tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return featureText("Dieses Bild kann nicht gelesen werden. Bitte ein anderes Foto wählen (z. B. kein RAW-Bild).",
                               "This image cannot be read. Please choose another photo (e.g. not a RAW image).")
        case .tooLarge:
            return featureText("Das Bild ist zu groß. Bitte ein anderes Foto wählen.", "The image is too large. Please choose another photo.")
        }
    }
}

/// Bereitet ein gewähltes Foto für den Upload auf: höchstens `maxPixel` an der langen Kante, JPEG ohne Metadaten, höchstens `maxBytes`.
/// Spiegel zu Android `JpegImagePreparer`. Erst über ImageIO (verkleinert, ohne das Vollbild zu dekodieren – auch 48-MP-, HEIC- und große
/// Dateien), sonst über `UIImage` als Rückfall. Wird die Grenze überschritten, wird die Qualität schrittweise gesenkt.
enum RVImagePrep {
    /// Obergrenze der Ausgangsdatei (ProRAW-Fotos können 75 MB haben; ImageIO verkleinert sie ohne volles Dekodieren).
    static let maxInputBytes = 150 * 1024 * 1024

    static func jpeg(from data: Data, maxPixel: CGFloat = 1600, maxBytes: Int = 5 * 1024 * 1024) throws -> Data {
        guard data.count <= maxInputBytes else { throw RVImagePrepError.tooLarge }
        guard let image = downscaled(data, maxPixel: maxPixel) else { throw RVImagePrepError.unreadable }
        for quality in [0.85, 0.75, 0.6, 0.45] as [CGFloat] {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        throw RVImagePrepError.tooLarge
    }

    private static func downscaled(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return UIImage(cgImage: thumbnail)
        }
        // Rückfall: über UIImage dekodieren und neu zeichnen (Ausrichtung wird dabei übernommen).
        guard let full = UIImage(data: data), full.size.width > 0, full.size.height > 0 else { return nil }
        let scale = min(1, maxPixel / max(full.size.width, full.size.height))
        let size = CGSize(width: floor(full.size.width * scale), height: floor(full.size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
    }
}
