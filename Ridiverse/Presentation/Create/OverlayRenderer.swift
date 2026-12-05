import SwiftUI
import AVFoundation
import UIKit

/// Text oder Sticker auf dem Video bzw. Foto. `position` ist der Mittelpunkt, 0…1 von links oben.
struct CreateOverlay: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var position = CGPoint(x: 0.5, y: 0.4)
    var isSticker = false

    /// Schriftgröße im Verhältnis zur Bildbreite (Vorschau und Ergebnis gleich).
    var scale: CGFloat { isSticker ? 0.18 : 0.07 }
}

/// Brennt Texte, Sticker und den Tempo-Verlauf ins Video bzw. Foto und mischt eine Sprachaufnahme dazu.
enum OverlayRenderer {
    enum Failure: Error { case noVideo, export }

    static func video(_ source: URL, overlays: [CreateOverlay], samples: [RideStickerSample], voice: URL?) async throws -> URL {
        if overlays.isEmpty && samples.isEmpty && voice == nil { return source }
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let natural = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let frameRate = try await videoTrack.load(.nominalFrameRate)
        let turned = CGRect(origin: .zero, size: natural).applying(transform)
        let size = CGSize(width: abs(turned.width), height: abs(turned.height))
        let full = CMTimeRange(start: .zero, duration: duration)

        let composition = AVMutableComposition()
        guard let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.export }
        try target.insertTimeRange(full, of: videoTrack, at: .zero)
        target.preferredTransform = transform

        var audioParameters: [AVMutableAudioMixInputParameters] = []
        if let audio = try await asset.loadTracks(withMediaType: .audio).first,
           let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try track.insertTimeRange(full, of: audio, at: .zero)
            let parameters = AVMutableAudioMixInputParameters(track: track)
            // Originalton leiser, damit die Sprachaufnahme verständlich bleibt.
            parameters.setVolume(voice == nil ? 1 : 0.35, at: .zero)
            audioParameters.append(parameters)
        }
        if let voice {
            let voiceAsset = AVURLAsset(url: voice)
            if let audio = try await voiceAsset.loadTracks(withMediaType: .audio).first,
               let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let recorded = try await voiceAsset.load(.duration)
                let length = CMTimeMinimum(recorded, duration)
                try track.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: audio, at: .zero)
                let parameters = AVMutableAudioMixInputParameters(track: track)
                parameters.setVolume(1, at: .zero)
                audioParameters.append(parameters)
            }
        }

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("created-\(UUID().uuidString).mp4")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.export }
        export.outputURL = output
        export.outputFileType = .mp4
        if !audioParameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = audioParameters
            export.audioMix = mix
        }
        if !overlays.isEmpty || !samples.isEmpty {
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = full
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: target)
            layer.setTransform(transform.concatenating(CGAffineTransform(translationX: -turned.minX, y: -turned.minY)), at: .zero)
            instruction.layerInstructions = [layer]
            let videoComposition = AVMutableVideoComposition()
            videoComposition.renderSize = size
            videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate > 0 ? frameRate.rounded() : 30))
            videoComposition.instructions = [instruction]
            videoComposition.animationTool = animationTool(size: size, overlays: overlays, samples: samples, duration: CMTimeGetSeconds(duration))
            export.videoComposition = videoComposition
        }
        await export.export()
        guard export.status == .completed else { throw Failure.export }
        return output
    }

    private static func textLayer(_ string: String, fontSize: CGFloat, center: CGPoint, width: CGFloat) -> CATextLayer {
        let layer = CATextLayer()
        let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy)
        layer.string = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: UIColor.white])
        layer.alignmentMode = .center
        layer.isWrapped = true
        let height = fontSize * 2.8
        layer.frame = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        layer.contentsScale = 2
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.85
        layer.shadowRadius = 5
        layer.shadowOffset = .zero
        return layer
    }

    private static func animationTool(size: CGSize, overlays: [CreateOverlay], samples: [RideStickerSample], duration: Double) -> AVVideoCompositionCoreAnimationTool {
        let parent = CALayer()
        let video = CALayer()
        parent.frame = CGRect(origin: .zero, size: size)
        video.frame = parent.frame
        parent.addSublayer(video)

        // Core-Animation-Koordinaten beginnen unten links, die Bearbeitung oben links.
        for overlay in overlays {
            let center = CGPoint(x: overlay.position.x * size.width, y: (1 - overlay.position.y) * size.height)
            parent.addSublayer(textLayer(overlay.text, fontSize: size.width * overlay.scale, center: center, width: size.width * 0.9))
        }
        for (index, sample) in samples.enumerated() {
            let start = sample.time
            let end = index + 1 < samples.count ? samples[index + 1].time : duration
            guard end > start, start < duration else { continue }
            let layer = textLayer(sample.label, fontSize: size.width * 0.055, center: CGPoint(x: size.width / 2, y: size.height * 0.2), width: size.width * 0.9)
            layer.opacity = 0
            let visible = CABasicAnimation(keyPath: "opacity")
            visible.fromValue = 1
            visible.toValue = 1
            visible.beginTime = start == 0 ? AVCoreAnimationBeginTimeAtZero : start
            visible.duration = end - start
            if index + 1 == samples.count {
                visible.fillMode = .forwards
                visible.isRemovedOnCompletion = false
            } else {
                visible.isRemovedOnCompletion = false
                visible.fillMode = .removed
            }
            layer.add(visible, forKey: "visible")
            parent.addSublayer(layer)
        }
        return AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: video, in: parent)
    }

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

    static func photo(_ data: Data, overlays: [CreateOverlay], filter: VideoFilter) -> Data? {
        guard var image = UIImage(data: data) else { return nil }
        if filter != .none, let normalized = normalized(image).cgImage {
            let filtered = filter.apply(CIImage(cgImage: normalized))
            if let result = CIContext().createCGImage(filtered, from: CIImage(cgImage: normalized).extent) { image = UIImage(cgImage: result) }
        }
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.85)
            shadow.shadowBlurRadius = size.width * 0.012
            for overlay in overlays {
                let fontSize = size.width * overlay.scale
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize, weight: .heavy), .foregroundColor: UIColor.white, .paragraphStyle: style, .shadow: shadow]
                let width = size.width * 0.9
                let box = (overlay.text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
                let origin = CGPoint(x: overlay.position.x * size.width - width / 2, y: overlay.position.y * size.height - box.height / 2)
                (overlay.text as NSString).draw(with: CGRect(origin: origin, size: CGSize(width: width, height: box.height)), options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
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
