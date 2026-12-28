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

/// Der Urheber hat seinen Ton gesperrt (auch wenn die Liste ihn eben noch angeboten hat).
struct SoundNotAllowedError: LocalizedError {
    var errorDescription: String? { featureText("Dieser Ton ist nicht zur Verwendung freigegeben.", "This sound is not available for reuse.") }
}

extension VideoSoundExtractor {
    /// Ton eines veröffentlichten Videos. Immer über die MP4-Fassung: AVAssetReader kann die Wiedergabeliste `.m3u8` nicht lesen.
    static func soundFile(videoUrl: String) async throws -> URL {
        if let mp4 = try? await VideoExport.download(videoUrl: videoUrl) {
            defer { try? FileManager.default.removeItem(at: mp4) }
            return try await extractAudio(from: mp4)
        }
        guard let stream = URL(string: videoUrl) else { throw ExtractError.notReadable }
        return try await extractAudio(from: stream)
    }

    /// „Diesen Sound verwenden“ (#73): holt die MP4-Fassung des Videos (AVAssetReader kann die Wiedergabeliste `.m3u8` nicht lesen,
    /// die MP4 schon), löst den Ton heraus und übergibt ihn mit der Quelle an den Erstellen-Ablauf (`CreateRequest`).
    @MainActor static func requestReuse(of short: ShortVideo) async throws {
        guard try await FeedRepository().canReuseSound(of: short.id) else { throw SoundNotAllowedError() }
        let audio = try await soundFile(videoUrl: short.videoUrl)
        let request = CreateRequest.shared
        request.reuseSoundURL = audio
        request.reuseSoundTitle = short.caption.isEmpty ? "@\(short.authorUsername)" : short.caption
        request.reuseSoundSourceVideoId = short.id
        request.reuseSoundSourceUid = short.authorUid
        request.reuseSoundSourceUsername = short.authorUsername
        request.pending = true
    }
}
