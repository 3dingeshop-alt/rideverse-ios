import SwiftUI
import AVFoundation
import Photos
import UIKit

/// Eigene Videos in der Fotomediathek speichern. Mit Plus unverändert, ohne Plus mit RideVerse-Wasserzeichen,
/// das in unregelmäßigen Abständen zwischen den Ecken springt (schwerer zu entfernen), und kurzem Abspann.
struct VideoSaveButton: View {
    let short: ShortVideo
    let isPlus: Bool
    @State private var busy = false
    @State private var done = false
    @State private var message: String?

    var body: some View {
        Button { Task { await save() } } label: {
            ZStack {
                RailIcon(systemImage: done ? "checkmark" : "arrow.down.to.line", tint: .white, count: nil)
                    .opacity(busy ? 0.25 : 1)
                if busy { ProgressView().tint(.white) }
            }
        }
        .disabled(busy)
        .accessibilityLabel(featureText("Video speichern", "Save video"))
        .alert(featureText("Video speichern", "Save video"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    @MainActor private func save() async {
        busy = true; done = false
        defer { busy = false }
        do {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                message = featureText("Bitte erlaube in den Einstellungen das Speichern in Fotos.", "Please allow saving to Photos in Settings.")
                return
            }
            let source = try await VideoExport.download(short)
            defer { try? FileManager.default.removeItem(at: source) }
            // Ohne Plus nie ohne Wasserzeichen speichern: schlägt es fehl, wird nichts gespeichert.
            let result = isPlus ? source : try await VideoExport.watermark(source, author: short.authorUsername)
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: result)
            }
            if result != source { try? FileManager.default.removeItem(at: result) }
            done = true
        } catch {
            message = featureText("Das Video konnte nicht gespeichert werden.", "The video could not be saved.")
        }
    }
}

enum VideoExport {
    private enum Failure: Error { case unavailable }

    /// MP4-Fassung des Videodienstes (gleiche Adresse wie die Wiedergabeliste, anderer Dateiname).
    static func download(_ short: ShortVideo) async throws -> URL {
        guard let playlist = URL(string: short.videoUrl), playlist.lastPathComponent == "playlist.m3u8" else { throw Failure.unavailable }
        let base = playlist.deletingLastPathComponent()
        for name in ["play_720p.mp4", "play_480p.mp4", "play_360p.mp4"] {
            let (temporary, response) = try await URLSession.shared.download(from: base.appendingPathComponent(name))
            if (response as? HTTPURLResponse)?.statusCode == 200 {
                let local = FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-\(UUID().uuidString).mp4")
                try FileManager.default.moveItem(at: temporary, to: local)
                return local
            }
        }
        throw Failure.unavailable
    }

    static func watermark(_ source: URL, author: String) async throws -> URL {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.unavailable }
        let natural = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let frameRate = try await videoTrack.load(.nominalFrameRate)
        let turned = CGRect(origin: .zero, size: natural).applying(transform)
        let size = CGSize(width: abs(turned.width), height: abs(turned.height))

        let composition = AVMutableComposition()
        guard let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.unavailable }
        let full = CMTimeRange(start: .zero, duration: duration)
        try target.insertTimeRange(full, of: videoTrack, at: .zero)
        if let audio = try await asset.loadTracks(withMediaType: .audio).first,
           let audioTarget = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try audioTarget.insertTimeRange(full, of: audio, at: .zero)
        }
        // Abspann: das letzte Bild wird kurz gehalten.
        let tail = CMTime(seconds: 0.1, preferredTimescale: 600)
        let outro = CMTime(seconds: 1.8, preferredTimescale: 600)
        guard CMTimeCompare(duration, tail) > 0 else { throw Failure.unavailable }
        try target.insertTimeRange(CMTimeRange(start: CMTimeSubtract(duration, tail), duration: tail), of: videoTrack, at: duration)
        target.scaleTimeRange(CMTimeRange(start: duration, duration: tail), toDuration: outro)

        let total = CMTimeAdd(duration, outro)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: total)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: target)
        layerInstruction.setTransform(transform.concatenating(CGAffineTransform(translationX: -turned.minX, y: -turned.minY)), at: .zero)
        instruction.layerInstructions = [layerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = size
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate > 0 ? frameRate.rounded() : 30))
        videoComposition.instructions = [instruction]
        videoComposition.animationTool = animationTool(size: size, author: author, videoSeconds: CMTimeGetSeconds(duration), totalSeconds: CMTimeGetSeconds(total))

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-share-\(UUID().uuidString).mp4")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.unavailable }
        export.outputURL = output
        export.outputFileType = .mp4
        export.videoComposition = videoComposition
        await export.export()
        guard export.status == .completed else { throw Failure.unavailable }
        return output
    }

    private static func text(_ string: String, fontSize: CGFloat, color: UIColor, frame: CGRect, alignment: CATextLayerAlignmentMode, italic: Bool = false) -> CATextLayer {
        let layer = CATextLayer()
        var font = UIFont.systemFont(ofSize: fontSize, weight: .black)
        if italic, let descriptor = font.fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) { font = UIFont(descriptor: descriptor, size: fontSize) }
        layer.string = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        layer.frame = frame
        layer.alignmentMode = alignment
        layer.truncationMode = .end
        layer.contentsScale = 2
        return layer
    }

    /// Logo, „RideVerse“ und Name auf einer dunklen Pille.
    private static func badge(unit: CGFloat, author: String) -> CALayer {
        let badge = CALayer()
        badge.frame = CGRect(x: 0, y: 0, width: unit * 9.2, height: unit * 2.6)
        badge.backgroundColor = UIColor.black.withAlphaComponent(0.45).cgColor
        badge.cornerRadius = unit * 1.3
        let logo = CALayer()
        logo.frame = CGRect(x: unit * 0.25, y: unit * 0.25, width: unit * 2.1, height: unit * 2.1)
        logo.contents = UIImage(named: "IconPreview-Original")?.cgImage
        logo.cornerRadius = unit * 1.05
        logo.masksToBounds = true
        badge.addSublayer(logo)
        badge.addSublayer(text("RideVerse", fontSize: unit * 0.95, color: .white, frame: CGRect(x: unit * 2.7, y: unit * 1.15, width: unit * 6.2, height: unit * 1.25), alignment: .left, italic: true))
        badge.addSublayer(text("@" + author, fontSize: unit * 0.65, color: UIColor.white.withAlphaComponent(0.85), frame: CGRect(x: unit * 2.7, y: unit * 0.3, width: unit * 6.2, height: unit * 0.9), alignment: .left))
        return badge
    }

    private static func animationTool(size: CGSize, author: String, videoSeconds: Double, totalSeconds: Double) -> AVVideoCompositionCoreAnimationTool {
        let parent = CALayer()
        let video = CALayer()
        parent.frame = CGRect(origin: .zero, size: size)
        video.frame = parent.frame
        parent.addSublayer(video)

        let unit = size.width / 20
        let mark = badge(unit: unit, author: author)
        // Ecken in Core-Animation-Koordinaten (Ursprung unten links), mit Abstand zu den Bedienleisten anderer Apps.
        let halfWidth = mark.bounds.width / 2 + unit, halfHeight = mark.bounds.height / 2
        let corners = [
            CGPoint(x: halfWidth, y: size.height * 0.88 - halfHeight),
            CGPoint(x: size.width - halfWidth, y: size.height * 0.88 - halfHeight),
            CGPoint(x: halfWidth, y: size.height * 0.2 + halfHeight),
            CGPoint(x: size.width - halfWidth, y: size.height * 0.2 + halfHeight),
        ]
        var times: [NSNumber] = [0]
        var positions: [NSValue] = []
        var scales: [NSNumber] = []
        var clock = 0.0
        var corner = Int.random(in: 0..<4)
        while clock < totalSeconds {
            let jitter = CGPoint(x: CGFloat.random(in: -unit * 0.5...unit * 0.5), y: CGFloat.random(in: -unit * 0.8...unit * 0.8))
            positions.append(NSValue(cgPoint: CGPoint(x: corners[corner].x + jitter.x, y: corners[corner].y + jitter.y)))
            scales.append(NSNumber(value: Double.random(in: 0.9...1.1)))
            clock = min(totalSeconds, clock + Double.random(in: 1.3...2.7))
            times.append(NSNumber(value: clock / totalSeconds))
            corner = (corner + Int.random(in: 1..<4)) % 4
        }
        mark.position = corners[corner]
        for (path, values) in [("position", positions as [Any]), ("transform.scale", scales as [Any])] {
            let jump = CAKeyframeAnimation(keyPath: path)
            jump.values = values
            jump.keyTimes = times
            jump.calculationMode = .discrete
            jump.duration = totalSeconds
            jump.beginTime = AVCoreAnimationBeginTimeAtZero
            jump.isRemovedOnCompletion = false
            jump.fillMode = .forwards
            mark.add(jump, forKey: path)
        }
        parent.addSublayer(mark)

        let end = CALayer()
        end.frame = parent.frame
        end.backgroundColor = UIColor.black.withAlphaComponent(0.92).cgColor
        let logo = CALayer()
        logo.frame = CGRect(x: size.width / 2 - unit * 3, y: size.height / 2, width: unit * 6, height: unit * 6)
        logo.contents = UIImage(named: "IconPreview-Original")?.cgImage
        end.addSublayer(logo)
        end.addSublayer(text("RideVerse", fontSize: unit * 2, color: .white, frame: CGRect(x: 0, y: size.height / 2 - unit * 2.8, width: size.width, height: unit * 2.6), alignment: .center, italic: true))
        end.addSublayer(text("@" + author, fontSize: unit, color: UIColor.white.withAlphaComponent(0.85), frame: CGRect(x: 0, y: size.height / 2 - unit * 4.4, width: size.width, height: unit * 1.5), alignment: .center))
        end.opacity = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = AVCoreAnimationBeginTimeAtZero + videoSeconds
        fade.duration = 0.3
        fade.isRemovedOnCompletion = false
        fade.fillMode = .forwards
        end.add(fade, forKey: "fade")
        parent.addSublayer(end)

        return AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: video, in: parent)
    }
}
