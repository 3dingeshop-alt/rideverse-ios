import UIKit
import AVFoundation

/// Macht aus gezeichneten Einzelbildern ein 9:16-Video (optional mit Ton) – vollständig auf dem iPhone, ohne Server.
enum PhoneVideoRenderer {
    static let size = CGSize(width: 1080, height: 1920)

    static func render(sound: URL?, seconds: Double = 8, animated: Double = 4,
                       frame: @escaping @MainActor (Double) -> CGImage?) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory
        let silent = folder.appendingPathComponent("RideVerse-silent.mp4")
        try? FileManager.default.removeItem(at: silent)
        try await writeFrames(seconds: seconds, animated: animated, frame: frame, to: silent)
        guard let sound else { return silent }

        let video = AVURLAsset(url: silent), audio = AVURLAsset(url: sound)
        let composition = AVMutableComposition()
        let length = try await video.load(.duration)
        guard let videoSource = try await video.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return silent }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: videoSource, at: .zero)
        // Lieber ein Fehler als ein stummes Video, wenn ein Sound gewählt wurde.
        guard let audioSource = try await audio.loadTracks(withMediaType: .audio).first,
              let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileReadCorruptFile) }
        // Maßgeblich ist der Bereich der Tonspur; kurze Sounds werden wiederholt.
        let range = try await audioSource.load(.timeRange)
        guard range.duration.seconds > 0.1 else { throw CocoaError(.fileReadCorruptFile) }
        var cursor = CMTime.zero
        while cursor < length {
            let piece = CMTimeMinimum(range.duration, length - cursor)
            try audioTrack.insertTimeRange(CMTimeRange(start: range.start, duration: piece), of: audioSource, at: cursor)
            cursor = cursor + piece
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

    private static func writeFrames(seconds: Double, animated: Double, frame: @escaping @MainActor (Double) -> CGImage?, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let fps: Int32 = 30, frames = Int(seconds * 30)
        var picture: CGImage?
        for index in 0..<frames {
            // Nach der Animation steht das Bild; dann muss nicht mehr neu gezeichnet werden.
            let time = Double(index) / 30
            if time <= animated || picture == nil { picture = await frame(min(time, animated)) }
            guard let cg = picture else { throw CocoaError(.fileWriteUnknown) }
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
            guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            var created: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &created)
            guard let buffer = created else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                       bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                context.draw(cg, in: CGRect(origin: .zero, size: size))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
