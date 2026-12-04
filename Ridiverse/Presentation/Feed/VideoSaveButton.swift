import SwiftUI
import AVFoundation
import Photos
import UIKit

/// Eigene Videos in der Fotomediathek speichern: mit kleinem RideVerse-Zeichen und einem Abspann am Ende (wie bei TikTok).
/// Fremde Videos bekommen den Knopf erst, wenn Ersteller das Herunterladen erlauben können (braucht den Server).
struct VideoSaveButton: View {
    let short: ShortVideo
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
            let source = try await VideoOutro.download(short)
            // Gelingt der Abspann nicht (ungewöhnliches Format), wird das Video unverändert gespeichert.
            let result = (try? await VideoOutro.render(source, author: short.authorUsername)) ?? source
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: result)
            }
            try? FileManager.default.removeItem(at: source)
            if result != source { try? FileManager.default.removeItem(at: result) }
            done = true
        } catch {
            message = featureText("Das Video konnte nicht gespeichert werden.", "The video could not be saved.")
        }
    }
}

enum VideoOutro {
    private enum Failure: Error { case unavailable }

    /// Lädt die MP4-Fassung des Videodienstes (gleiche Adresse wie die Wiedergabeliste, anderer Dateiname).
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

    /// Zeichen oben links während des Videos, danach rund 2 Sekunden Abspann auf dem letzten Bild.
    static func render(_ source: URL, author: String) async throws -> URL {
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
        // Das letzte Bild wird als Hintergrund für den Abspann gedehnt.
        let tail = CMTime(seconds: 0.1, preferredTimescale: 600)
        let outro = CMTime(seconds: 2.2, preferredTimescale: 600)
        guard CMTimeCompare(duration, tail) > 0 else { throw Failure.unavailable }
        try target.insertTimeRange(CMTimeRange(start: CMTimeSubtract(duration, tail), duration: tail), of: videoTrack, at: duration)
        target.scaleTimeRange(CMTimeRange(start: duration, duration: tail), toDuration: outro)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: CMTimeAdd(duration, outro))
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: target)
        layerInstruction.setTransform(transform.concatenating(CGAffineTransform(translationX: -turned.minX, y: -turned.minY)), at: .zero)
        instruction.layerInstructions = [layerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = size
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate > 0 ? frameRate.rounded() : 30))
        videoComposition.instructions = [instruction]
        videoComposition.animationTool = overlay(size: size, author: author, outroStart: CMTimeGetSeconds(duration))

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-share-\(UUID().uuidString).mp4")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.unavailable }
        export.outputURL = output
        export.outputFileType = .mp4
        export.videoComposition = videoComposition
        await export.export()
        guard export.status == .completed else { throw Failure.unavailable }
        return output
    }

    private static func text(_ string: String, fontSize: CGFloat, color: UIColor, frame: CGRect, alignment: CATextLayerAlignmentMode) -> CATextLayer {
        let layer = CATextLayer()
        let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy)
        layer.string = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        layer.frame = frame
        layer.alignmentMode = alignment
        layer.contentsScale = 2
        layer.shadowOpacity = 0.7
        layer.shadowRadius = 4
        return layer
    }

    private static func overlay(size: CGSize, author: String, outroStart: Double) -> AVVideoCompositionCoreAnimationTool {
        let parent = CALayer()
        let video = CALayer()
        parent.frame = CGRect(origin: .zero, size: size)
        video.frame = parent.frame
        parent.addSublayer(video)

        let unit = size.width / 20
        // Core-Animation-Koordinaten beginnen unten links.
        let mark = text("RideVerse  @" + author, fontSize: unit * 0.8, color: .white,
                        frame: CGRect(x: unit, y: size.height - unit * 2.6, width: size.width - unit * 2, height: unit * 1.3), alignment: .left)
        parent.addSublayer(mark)

        let end = CALayer()
        end.frame = parent.frame
        end.backgroundColor = UIColor(red: 0.027, green: 0.035, blue: 0.051, alpha: 0.92).cgColor
        let lime = UIColor(red: 0.776, green: 1.0, blue: 0.239, alpha: 1)
        end.addSublayer(text("RideVerse", fontSize: unit * 2.6, color: lime,
                             frame: CGRect(x: 0, y: size.height / 2, width: size.width, height: unit * 3.4), alignment: .center))
        end.addSublayer(text("@" + author, fontSize: unit, color: .white,
                             frame: CGRect(x: 0, y: size.height / 2 - unit * 2, width: size.width, height: unit * 1.6), alignment: .center))
        end.opacity = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = AVCoreAnimationBeginTimeAtZero + outroStart
        fade.duration = 0.35
        fade.isRemovedOnCompletion = false
        fade.fillMode = .forwards
        end.add(fade, forKey: "fade")
        parent.addSublayer(end)

        return AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: video, in: parent)
    }
}
