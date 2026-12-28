import AVFoundation
import CoreImage
import UIKit

enum StudioError: Error { case noVideo, export }

/// Setzt ein `ClipProject` zusammen. Dieselbe Komposition dient der Vorschau und dem fertigen Video.
struct StudioComposition {
    let composition: AVMutableComposition
    let videoTrack: AVMutableCompositionTrack
    /// Bildgröße des fertigen Videos.
    let size: CGSize
    let frameRate: Int32
    let segments: [StudioSegment]
    fileprivate let audio: [AudioTrack]

    fileprivate enum AudioKind { case original, sound, voice }
    fileprivate struct AudioTrack {
        let kind: AudioKind
        let track: AVMutableCompositionTrack
    }

    var hasOriginalAudio: Bool { audio.contains { $0.kind == .original } }

    static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }

    static func build(_ project: ClipProject, sound: URL?) async throws -> StudioComposition {
        let composition = AVMutableComposition()
        guard !project.clips.isEmpty,
              let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw StudioError.noVideo }
        var original: AVMutableCompositionTrack?
        var cursor = CMTime.zero
        var segments: [StudioSegment] = []
        var size = CGSize.zero
        var frameRate: Float = 30
        // Geteilte Clips stammen aus derselben Datei; jede Datei nur einmal öffnen.
        var sources: [URL: Source] = [:]

        for clip in project.clips {
            let source: Source
            if let known = sources[clip.url] { source = known } else {
                source = try await Source.load(clip.url)
                sources[clip.url] = source
            }
            if size == .zero {
                size = Self.outputSize(source.turnedSize)
                frameRate = source.frameRate
            }
            let wanted = CMTimeRange(start: time(clip.start), end: time(clip.end))
            let range = wanted.intersection(source.videoRange)
            guard range.duration.seconds > 0 else { continue }
            try video.insertTimeRange(range, of: source.video, at: cursor)
            if let track = source.audio {
                let part = range.intersection(source.audioRange)
                if part.duration.seconds > 0 {
                    if original == nil { original = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
                    try original?.insertTimeRange(part, of: track, at: CMTimeAdd(cursor, CMTimeSubtract(part.start, range.start)))
                }
            }
            var length = range.duration
            if clip.speed != 1 {
                length = CMTimeMultiplyByFloat64(range.duration, multiplier: 1 / clip.speed)
                composition.scaleTimeRange(CMTimeRange(start: cursor, duration: range.duration), toDuration: length)
            }
            segments.append(StudioSegment(range: CMTimeRange(start: cursor, duration: length), transform: source.transform))
            cursor = CMTimeAdd(cursor, length)
        }
        withExtendedLifetime(sources) {}
        guard !segments.isEmpty, cursor.seconds > 0 else { throw StudioError.noVideo }
        // Beim Umrechnen von Zeitlupe können Spuren um Bruchteile länger sein; der letzte Abschnitt deckt sie mit ab.
        if CMTimeCompare(composition.duration, cursor) > 0, let last = segments.popLast() {
            segments.append(StudioSegment(range: CMTimeRange(start: last.range.start, end: composition.duration), transform: last.transform))
        }

        var audio: [AudioTrack] = []
        if let original { audio.append(AudioTrack(kind: .original, track: original)) }
        if let sound, let track = try await addSound(sound, to: composition, until: cursor) { audio.append(AudioTrack(kind: .sound, track: track)) }
        if let voice = project.voiceURL, let track = try await addVoice(voice, at: time(project.voiceStart), to: composition, until: cursor) {
            audio.append(AudioTrack(kind: .voice, track: track))
        }
        let rate = Int32(min(60, max(24, frameRate.rounded())))
        return StudioComposition(composition: composition, videoTrack: video, size: size, frameRate: rate, segments: segments, audio: audio)
    }

    /// Der Sound läuft in Schleife bis zum Ende des Videos.
    private static func addSound(_ url: URL, to composition: AVMutableComposition, until end: CMTime) async throws -> AVMutableCompositionTrack? {
        let asset = AVURLAsset(url: url)
        defer { withExtendedLifetime(asset) {} }
        guard let source = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let available = try await source.load(.timeRange)
        guard available.duration.seconds.isFinite, available.duration.seconds > 0.05,
              let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        var cursor = CMTime.zero
        while CMTimeCompare(cursor, end) < 0 {
            let part = CMTimeMinimum(available.duration, CMTimeSubtract(end, cursor))
            try track.insertTimeRange(CMTimeRange(start: available.start, duration: part), of: source, at: cursor)
            cursor = CMTimeAdd(cursor, part)
        }
        return track
    }

    private static func addVoice(_ url: URL, at start: CMTime, to composition: AVMutableComposition, until end: CMTime) async throws -> AVMutableCompositionTrack? {
        let asset = AVURLAsset(url: url)
        defer { withExtendedLifetime(asset) {} }
        guard CMTimeCompare(start, end) < 0, let source = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let available = try await source.load(.timeRange)
        let length = CMTimeMinimum(available.duration, CMTimeSubtract(end, start))
        guard length.seconds > 0, let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        try track.insertTimeRange(CMTimeRange(start: available.start, duration: length), of: source, at: start)
        return track
    }

    /// Höchstens Full HD, gerade Pixelzahlen (Vorgabe von H.264).
    static func outputSize(_ size: CGSize, longest: CGFloat = 1920) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: 1080, height: 1920) }
        let scale = min(1, longest / max(size.width, size.height))
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * scale / 2).rounded() * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }

    func audioMix(_ project: ClipProject, hasSound: Bool) -> AVAudioMix? {
        guard !audio.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = audio.map { item in
            let parameters = AVMutableAudioMixInputParameters(track: item.track)
            let volume: Double
            switch item.kind {
            case .original: volume = project.micLevel ?? (hasSound ? 0 : 1)
            case .sound: volume = project.soundVolume
            case .voice: volume = project.voiceVolume
            }
            parameters.setVolume(Float(volume), at: .zero)
            return parameters
        }
        return mix
    }

    /// `layers` nur beim fertigen Video; in der Vorschau liegen Texte und Sticker als verschiebbare Ansichten darüber.
    func videoComposition(filter: VideoFilter, strength: Double, longest: CGFloat, layers: [StudioLayer] = []) -> AVVideoComposition {
        let result = AVMutableVideoComposition()
        result.customVideoCompositorClass = StudioCompositor.self
        result.renderSize = Self.outputSize(size, longest: longest)
        result.frameDuration = CMTime(value: 1, timescale: frameRate)
        // Fester Farbraum: HDR-Aufnahmen werden dabei in normale Farben umgerechnet.
        result.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        result.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        result.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        result.instructions = segments.map {
            StudioInstruction(segment: $0, trackID: videoTrack.trackID, filter: filter, strength: strength, layers: layers)
        }
        return result
    }

    private struct Source {
        /// Spuren halten ihre Datei nicht selbst fest. Ohne diesen Verweis ist sie beim Einfügen schon weg und der Schnitt schlägt fehl.
        let asset: AVURLAsset
        let video: AVAssetTrack
        let audio: AVAssetTrack?
        let videoRange: CMTimeRange
        let audioRange: CMTimeRange
        let transform: CGAffineTransform
        let turnedSize: CGSize
        let frameRate: Float

        static func load(_ url: URL) async throws -> Source {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw StudioError.noVideo }
            let audio = try await asset.loadTracks(withMediaType: .audio).first
            let natural = try await video.load(.naturalSize)
            let transform = try await video.load(.preferredTransform)
            let turned = CGRect(origin: .zero, size: natural).applying(transform)
            let videoRange = try await video.load(.timeRange)
            let audioRange = try await audio?.load(.timeRange) ?? CMTimeRange.zero
            let rate = try await video.load(.nominalFrameRate)
            return Source(asset: asset, video: video, audio: audio, videoRange: videoRange, audioRange: audioRange, transform: transform,
                          turnedSize: CGSize(width: abs(turned.width), height: abs(turned.height)), frameRate: rate > 0 ? rate : 30)
        }
    }
}

struct StudioSegment {
    let range: CMTimeRange
    let transform: CGAffineTransform
}

/// Fertig gezeichneter Text, Sticker oder Tempo-Stand mit Zeitraum.
struct StudioLayer {
    let images: [CIImage]
    /// Dauer eines Durchlaufs bei bewegten Stickern.
    let loop: Double
    let start: Double
    let end: Double
    /// Mittelpunkt 0…1 von links oben.
    let position: CGPoint
    /// Breite im Verhältnis zur Bildbreite.
    let width: CGFloat
    let rotation: Double

    func image(at time: Double) -> CIImage? {
        guard time >= start, time < end, !images.isEmpty else { return nil }
        guard images.count > 1, loop > 0 else { return images[0] }
        let phase = (time - start).truncatingRemainder(dividingBy: loop) / loop
        return images[min(images.count - 1, Int(phase * Double(images.count)))]
    }

    /// Zeichnet alle Texte, Sticker und das Tempo einmal in der Zielgröße.
    @MainActor static func make(_ project: ClipProject, canvasWidth: CGFloat) -> [StudioLayer] {
        let total = project.duration
        var layers = project.overlays.compactMap { overlay -> StudioLayer? in
            let end = overlay.end ?? total + 1
            if !overlay.frames.isEmpty {
                return StudioLayer(images: overlay.frames.map { CIImage(cgImage: $0) }, loop: overlay.duration, start: overlay.start, end: end,
                                   position: overlay.position, width: overlay.scale, rotation: overlay.rotation)
            }
            guard let stamp = TextStamp.image(overlay, canvasWidth: canvasWidth).cgImage else { return nil }
            return StudioLayer(images: [CIImage(cgImage: stamp)], loop: 0, start: overlay.start, end: end,
                               position: overlay.position, width: CGFloat(stamp.width) / canvasWidth, rotation: overlay.rotation)
        }
        // Gleiche Anzeige nur einmal zeichnen (im Stand steht minutenlang dieselbe Zahl).
        var drawn: [String: CGImage] = [:]
        let place = RideStickerLook.shared.position
        for span in project.tempoSpans {
            let image: CGImage
            if let known = drawn[span.sample.label] { image = known } else {
                guard let fresh = RideStickerLook.shared.image(span.sample, videoWidth: canvasWidth) else { continue }
                drawn[span.sample.label] = fresh
                image = fresh
            }
            layers.append(StudioLayer(images: [CIImage(cgImage: image)], loop: 0, start: span.start, end: span.end,
                                      position: place, width: CGFloat(image.width) / canvasWidth, rotation: 0))
        }
        return layers
    }
}

final class StudioInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid

    let trackID: CMPersistentTrackID
    let transform: CGAffineTransform
    let filter: VideoFilter
    let strength: Double
    let layers: [StudioLayer]

    init(segment: StudioSegment, trackID: CMPersistentTrackID, filter: VideoFilter, strength: Double, layers: [StudioLayer]) {
        timeRange = segment.range
        requiredSourceTrackIDs = [NSNumber(value: trackID)]
        self.trackID = trackID
        transform = segment.transform
        self.filter = filter
        self.strength = strength
        self.layers = layers
    }
}

/// Dreht, passt ein, filtert und legt Texte und Sticker auf – ein Durchgang je Bild.
final class StudioCompositor: NSObject, AVVideoCompositing {
    let sourcePixelBufferAttributes: [String: Any]? = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_32BGRA]
    ]
    let requiredPixelBufferAttributesForRenderContext: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]

    private static let colorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let queue = DispatchQueue(label: "rideverse.studio.compositor", qos: .userInitiated)

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            autoreleasepool {
                guard let instruction = request.videoCompositionInstruction as? StudioInstruction,
                      let target = request.renderContext.newPixelBuffer() else {
                    request.finish(with: StudioError.export)
                    return
                }
                let bounds = CGRect(origin: .zero, size: request.renderContext.size)
                let time = CMTimeGetSeconds(request.compositionTime)
                var image = CIImage(color: .black).cropped(to: bounds)
                if let source = request.sourceFrame(byTrackID: instruction.trackID) {
                    let picture = Self.fit(CIImage(cvPixelBuffer: source), transform: instruction.transform, into: bounds)
                    image = instruction.filter.apply(picture, strength: instruction.strength).cropped(to: picture.extent).composited(over: image)
                }
                for layer in instruction.layers {
                    guard let picture = layer.image(at: time) else { continue }
                    image = Self.place(picture, layer: layer, in: bounds).composited(over: image)
                }
                context.render(image.cropped(to: bounds), to: target, bounds: bounds, colorSpace: Self.colorSpace)
                request.finish(withComposedVideoFrame: target)
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {}

    /// Videospuren drehen mit Ursprung oben links, Core Image rechnet von unten links: spiegeln, drehen, zurückspiegeln.
    private static func fit(_ image: CIImage, transform: CGAffineTransform, into bounds: CGRect) -> CIImage {
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: image.extent.height)
        let turn = flip.concatenating(transform)
        let turned = image.extent.applying(turn)
        let upright = turn.concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -turned.minX, ty: turned.maxY))
        let scale = min(bounds.width / turned.width, bounds.height / turned.height)
        let offset = CGAffineTransform(translationX: (bounds.width - turned.width * scale) / 2, y: (bounds.height - turned.height * scale) / 2)
        return image.transformed(by: upright.concatenating(CGAffineTransform(scaleX: scale, y: scale)).concatenating(offset))
    }

    private static func place(_ image: CIImage, layer: StudioLayer, in bounds: CGRect) -> CIImage {
        let scale = bounds.width * layer.width / max(1, image.extent.width)
        let center = CGPoint(x: layer.position.x * bounds.width, y: (1 - layer.position.y) * bounds.height)
        let transform = CGAffineTransform(translationX: -image.extent.midX, y: -image.extent.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(rotationAngle: -CGFloat(layer.rotation)))
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        return image.transformed(by: transform)
    }
}
