import AVFoundation
import UIKit

/// Schreibt das fertige Video in einem einzigen Durchgang (H.264, normale Farben, höchstens Full HD, ohne Standortdaten).
enum StudioExport {
    static func video(_ project: ClipProject, sound: URL?, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let built = try await StudioComposition.build(project, sound: sound)
        try MediaProblem.requireSpace(seconds: built.composition.duration.seconds)
        let layers = await StudioLayer.make(project, canvasWidth: built.size.width)
        let picture = built.videoComposition(filter: project.filter, strength: project.filterStrength, longest: 1920, layers: layers)
        let mix = built.audioMix(project, hasSound: sound != nil)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString).mp4")
        let work = Task.detached(priority: .userInitiated) {
            try await write(built, picture: picture, mix: mix, to: output, progress: progress)
        }
        do {
            try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        StudioReady.mark(output)
        return output
    }

    private static func write(_ built: StudioComposition, picture: AVVideoComposition, mix: AVAudioMix?, to url: URL,
                              progress: @escaping @MainActor (Double) -> Void) async throws {
        let reader = try AVAssetReader(asset: built.composition)
        let videoOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [built.videoTrack], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        videoOutput.videoComposition = picture
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw StudioError.export }
        reader.add(videoOutput)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let size = picture.renderSize
        // Rund 10 Mbit/s bei Full HD und 30 Bildern; kleinere Bilder brauchen weniger.
        let pixels = Double(size.width * size.height)
        let rate = pixels / (1080 * 1920) * 10_000_000 * (built.frameRate > 40 ? 1.4 : 1)
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(max(2_500_000, rate)),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalDurationKey: 2
            ]
        ])
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw StudioError.export }
        writer.add(videoInput)

        var audioOutput: AVAssetReaderAudioMixOutput?
        var audioInput: AVAssetWriterInput?
        let audioTracks = built.composition.tracks(withMediaType: .audio)
        if !audioTracks.isEmpty {
            let source = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
                AVFormatIDKey: Int(kAudioFormatLinearPCM), AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
            ])
            source.audioMix = mix
            source.audioTimePitchAlgorithm = .spectral
            let target = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000
            ])
            target.expectsMediaDataInRealTime = false
            if reader.canAdd(source), writer.canAdd(target) {
                reader.add(source)
                writer.add(target)
                audioOutput = source
                audioInput = target
            }
        }

        guard reader.startReading() else { throw reader.error ?? StudioError.export }
        guard writer.startWriting() else { throw writer.error ?? StudioError.export }
        writer.startSession(atSourceTime: .zero)

        let total = max(0.1, built.composition.duration.seconds)
        var videoDone = false
        var audioDone = audioInput == nil
        var reported = 0.0
        do {
            while !videoDone || !audioDone {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? StudioError.export }
                var moved = false
                if !videoDone, videoInput.isReadyForMoreMediaData {
                    moved = true
                    if let sample = videoOutput.copyNextSampleBuffer() {
                        guard videoInput.append(sample) else { throw writer.error ?? StudioError.export }
                        let done = min(1, CMSampleBufferGetPresentationTimeStamp(sample).seconds / total)
                        if done - reported >= 0.02 {
                            reported = done
                            let value = done
                            Task { @MainActor in progress(value) }
                        }
                    } else {
                        videoInput.markAsFinished()
                        videoDone = true
                    }
                }
                if !audioDone, let audioOutput, let audioInput, audioInput.isReadyForMoreMediaData {
                    moved = true
                    if let sample = audioOutput.copyNextSampleBuffer() {
                        guard audioInput.append(sample) else { throw writer.error ?? StudioError.export }
                    } else {
                        audioInput.markAsFinished()
                        audioDone = true
                    }
                }
                if !moved { try await Task.sleep(nanoseconds: 4_000_000) }
            }
            // Ein abgebrochenes Lesen liefert einfach keine Bilder mehr; ohne diese Prüfung entstünde ein zu kurzes Video.
            guard reader.status == .completed else { throw reader.error ?? StudioError.export }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? StudioError.export }
    }
}

/// Merkt sich an der genauen Dateigröße, welche Videos schon fertig für den Upload sind. So wird ein Video nicht ein zweites Mal
/// komprimiert, auch wenn es inzwischen als Entwurf kopiert wurde.
enum StudioReady {
    private static let key = "rideverse.studio.ready"

    private static func size(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
    }

    static func mark(_ url: URL) {
        guard let size = size(url) else { return }
        let known = UserDefaults.standard.array(forKey: key) as? [Int] ?? []
        UserDefaults.standard.set(Array(([size] + known).prefix(10)), forKey: key)
    }

    static func contains(_ url: URL) -> Bool {
        guard let size = size(url) else { return false }
        return (UserDefaults.standard.array(forKey: key) as? [Int] ?? []).contains(size)
    }
}
