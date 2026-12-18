import UIKit
import AVFoundation

/// Macht aus einem Bild ein 9:16-Video (langsamer Zoom, optional Ton) – vollständig auf dem iPhone, ohne Server.
enum PhoneVideoRenderer {
    static let size = CGSize(width: 1080, height: 1920)

    static func render(image: UIImage, sound: URL?, seconds: Double = 8) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory
        let silent = folder.appendingPathComponent("RideVerse-silent.mp4")
        try? FileManager.default.removeItem(at: silent)
        try await writeFrames(image: image, seconds: seconds, to: silent)
        guard let sound else { return silent }

        let video = AVURLAsset(url: silent), audio = AVURLAsset(url: sound)
        let composition = AVMutableComposition()
        let length = try await video.load(.duration)
        guard let videoSource = try await video.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return silent }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: videoSource, at: .zero)
        if let audioSource = try await audio.loadTracks(withMediaType: .audio).first,
           let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let available = try await audio.load(.duration)
            try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(available, length)), of: audioSource, at: .zero)
        }
        let target = folder.appendingPathComponent("RideVerse-Video.mp4")
        try? FileManager.default.removeItem(at: target)
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { return silent }
        export.outputURL = target
        export.outputFileType = .mp4
        await export.export()
        if let error = export.error { throw error }
        return target
    }

    private static func writeFrames(image: UIImage, seconds: Double, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        writer.add(input)
        guard writer.startWriting(), let cg = image.cgImage else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let fps: Int32 = 30, frames = Int(seconds * 30)
        for index in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
            guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            var created: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
            guard let buffer = created else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                       bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                let zoom = 1 + 0.08 * Double(index) / Double(frames)
                let width = size.width * zoom, height = size.height * zoom
                context.draw(cg, in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
