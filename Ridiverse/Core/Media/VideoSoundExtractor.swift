import AVFoundation

/// Extrahiert die Original-Tonspur eines Videos (Bunny-Stream-HLS) in eine lokale Audiodatei, um sie wie einen
/// CC0-Sound aus `VideoSoundPicker` in ein neues Video zu mischen ("Diesen Sound verwenden", TikTok-Prinzip, #73).
/// Nutzt denselben AVAssetReader/-Writer-Weg, mit dem viele Apps Ton aus einem Stream lösen; ein HLS-Quell-Asset
/// ohne DRM lässt sich so lesen, auch wenn `AVAssetExportSession` dafür nicht zuverlässig ist.
enum VideoSoundExtractor {
    enum ExtractError: Error { case noAudioTrack, notReadable, failed }

    static func extractAudio(from videoUrl: URL) async throws -> URL {
        let asset = AVURLAsset(url: videoUrl)
        guard try await asset.load(.isReadable) else { throw ExtractError.notReadable }
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else { throw ExtractError.noAudioTrack }

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-reused-sound-\(UUID().uuidString).m4a")

        guard let reader = try? AVAssetReader(asset: asset) else { throw ExtractError.failed }
        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        guard reader.canAdd(readerOutput) else { throw ExtractError.failed }
        reader.add(readerOutput)

        guard let writer = try? AVAssetWriter(outputURL: output, fileType: .m4a) else { throw ExtractError.failed }
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 44100,
            AVEncoderBitRateKey: 128000,
        ])
        writerInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(writerInput) else { throw ExtractError.failed }
        writer.add(writerInput)

        guard reader.startReading() else { throw ExtractError.failed }
        guard writer.startWriting() else { throw ExtractError.failed }
        writer.startSession(atSourceTime: .zero)

        let queue = DispatchQueue(label: "rideverse.sound-extract")
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writerInput.requestMediaDataWhenReady(on: queue) {
                while writerInput.isReadyForMoreMediaData {
                    if let sample = readerOutput.copyNextSampleBuffer() {
                        writerInput.append(sample)
                    } else {
                        writerInput.markAsFinished()
                        continuation.resume()
                        return
                    }
                }
            }
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw ExtractError.failed }
        return output
    }
}
