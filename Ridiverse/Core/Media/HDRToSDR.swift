import AVFoundation

/// HDR-Videos spielen nach dem Umwandeln beim Videodienst auf iPhones nicht ab. Deshalb gehen Videos immer in normalem Farbraum (Rec. 709) hoch.
enum HDRToSDR {
    /// Liefert eine neue Datei in Rec. 709 oder `nil`, wenn das Video kein HDR ist oder die Umwandlung scheitert.
    static func convert(_ url: URL) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let traits = try? await track.load(.mediaCharacteristics), traits.contains(.containsHDRVideo),
              let composition = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset),
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { return nil }
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("sdr-\(UUID().uuidString).mp4")
        session.videoComposition = composition
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: output)
            return nil
        }
        return output
    }
}
