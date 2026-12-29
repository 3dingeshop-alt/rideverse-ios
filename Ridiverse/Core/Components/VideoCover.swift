import AVFoundation
import UIKit

/// Vorschaubild eines Videos. Fehlt es, scheitert es oder ist es schwarz (Video beginnt dunkel), kommt ein Bild aus dem Video selbst.
enum VideoCover {
    private static let imageName = "thumbnail.jpg"
    private static let playlistName = "playlist.m3u8"

    /// Adresse zum Anzeigen: das Vorschaubild, sonst das des Videodienstes, sonst das Video.
    static func address(thumbnail: String?, video: String) -> String? {
        if let thumbnail, !thumbnail.isEmpty { return thumbnail }
        guard let url = URL(string: video), url.scheme == "https" else { return nil }
        return url.lastPathComponent == playlistName ? url.deletingLastPathComponent().appendingPathComponent(imageName).absoluteString : video
    }

    static func isVideo(_ url: URL) -> Bool { ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) }
    static func handles(_ url: URL) -> Bool { isVideo(url) || url.lastPathComponent == imageName }

    static func frame(for url: URL) async -> UIImage? {
        let folder = url.deletingLastPathComponent()
        let sources = isVideo(url) ? [url] : ["play_360p.mp4", "play_480p.mp4", "play_720p.mp4", "play_240p.mp4"].map { folder.appendingPathComponent($0) }
        for source in sources {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 720, height: 1280)
            var last: UIImage?
            for second in [1.0, 3.0] {
                if Task.isCancelled { return nil }
                guard let picture = try? await generator.image(at: CMTime(seconds: second, preferredTimescale: 600)).image else { break }
                let image = UIImage(cgImage: picture)
                if !isBlack(image) { return image }
                last = image
            }
            if let last { return last }
        }
        return nil
    }

    /// Fast überall schwarz; ein Nachtvideo mit Lichtern zählt nicht dazu.
    static func isBlack(_ image: UIImage) -> Bool {
        guard let source = image.cgImage else { return false }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn && pixels.allSatisfy { $0 < 14 }
    }
}
