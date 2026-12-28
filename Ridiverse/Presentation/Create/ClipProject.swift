import Foundation
import CoreGraphics

/// Gewählter Sound samt Herkunft (für „Diesen Sound verwenden“).
struct ChosenSound: Equatable {
    var url: URL
    var title: String
    var videoId: String?
    var uid: String?
    var username: String?
}

/// Ein Abschnitt aus der Kamera.
struct RecordedClip: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let duration: Double
    let samples: [RideStickerSample]
}

/// Ein Clip auf der Zeitleiste. `start`/`end` zählen in Sekunden der Originaldatei.
struct TimelineClip: Identifiable, Equatable {
    var id = UUID()
    let url: URL
    let sourceDuration: Double
    var start: Double
    var end: Double
    var speed: Double = 1
    /// Tempo-Verlauf in Zeiten der Originaldatei.
    var samples: [RideStickerSample] = []

    /// Länge im fertigen Video.
    var duration: Double { max(0, (end - start) / speed) }
}

/// Tempo-Sticker auf der Zeitleiste des fertigen Videos.
struct TempoSpan: Equatable {
    let start: Double
    let end: Double
    let sample: RideStickerSample
}

/// Alles, was am Video bearbeitet wurde. Reine Daten: Vorschau und Ergebnis entstehen daraus, gespeichert wird erst am Ende.
struct ClipProject: Equatable {
    static let minimumClip = 0.3
    static let minimumOverlay = 0.3
    static let speeds: [Double] = [0.3, 0.5, 1, 1.5, 2, 3]

    var clips: [TimelineClip] = []
    var overlays: [CreateOverlay] = []
    var filter: VideoFilter = .none
    var filterStrength = 1.0
    var voiceURL: URL?
    var voiceStart = 0.0
    var voiceDuration = 0.0
    var voiceVolume = 1.0
    var soundVolume = 1.0
    /// Lautstärke des Originaltons; ohne eigene Wahl an, mit gewähltem Sound aus.
    var micLevel: Double?

    var duration: Double { clips.reduce(0) { $0 + $1.duration } }

    func startTime(of id: UUID) -> Double {
        var time = 0.0
        for clip in clips {
            if clip.id == id { return time }
            time += clip.duration
        }
        return 0
    }

    /// Clip an dieser Stelle samt Abstand zu seinem Anfang.
    func clip(at time: Double) -> (index: Int, offset: Double)? {
        var cursor = 0.0
        for (index, clip) in clips.enumerated() {
            if time < cursor + clip.duration || index == clips.count - 1 {
                return (index, min(clip.duration, max(0, time - cursor)))
            }
            cursor += clip.duration
        }
        return nil
    }

    func canSplit(at time: Double) -> Bool {
        guard let hit = clip(at: time) else { return false }
        return hit.offset >= Self.minimumClip && clips[hit.index].duration - hit.offset >= Self.minimumClip
    }

    /// Teilt den Clip an dieser Stelle und liefert den hinteren Teil.
    @discardableResult
    mutating func split(at time: Double) -> UUID? {
        guard canSplit(at: time), let hit = clip(at: time) else { return nil }
        let cut = clips[hit.index].start + hit.offset * clips[hit.index].speed
        var tail = clips[hit.index]
        tail.id = UUID()
        tail.start = cut
        clips[hit.index].end = cut
        clips.insert(tail, at: hit.index + 1)
        return tail.id
    }

    mutating func remove(_ id: UUID) {
        clips.removeAll { $0.id == id }
        fitToDuration()
    }

    mutating func duplicate(_ id: UUID) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        var copy = clips[index]
        copy.id = UUID()
        clips.insert(copy, at: index + 1)
    }

    mutating func move(_ id: UUID, by offset: Int) {
        guard let index = clips.firstIndex(where: { $0.id == id }), clips.indices.contains(index + offset) else { return }
        clips.swapAt(index, index + offset)
    }

    mutating func setSpeed(_ speed: Double, for id: UUID) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[index].speed = min(4, max(0.25, speed))
        fitToDuration()
    }

    /// Kürzt oder verlängert innerhalb der Originaldatei.
    mutating func trim(_ id: UUID, start: Double? = nil, end: Double? = nil) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        let shortest = Self.minimumClip * clips[index].speed
        if let start { clips[index].start = max(0, min(start, clips[index].end - shortest)) }
        if let end { clips[index].end = min(clips[index].sourceDuration, max(end, clips[index].start + shortest)) }
    }

    /// Texte, Sticker und Stimme bleiben innerhalb des Videos.
    mutating func fitToDuration() {
        let total = duration
        guard total > 0 else { return }
        for index in overlays.indices {
            overlays[index].start = max(0, min(overlays[index].start, total - Self.minimumOverlay))
            if let end = overlays[index].end { overlays[index].end = end >= total ? nil : max(end, overlays[index].start + Self.minimumOverlay) }
        }
        if voiceStart >= total { voiceURL = nil; voiceStart = 0; voiceDuration = 0 }
    }

    var hasTempo: Bool { clips.contains { !$0.samples.isEmpty } }

    /// Tempo-Verlauf auf die Zeitachse des fertigen Videos umgerechnet (nach Schnitt, Reihenfolge und Zeitlupe).
    var tempoSpans: [TempoSpan] {
        var spans: [TempoSpan] = []
        var cursor = 0.0
        for clip in clips {
            for (index, sample) in clip.samples.enumerated() {
                let next = index + 1 < clip.samples.count ? clip.samples[index + 1].time : clip.sourceDuration
                let from = max(clip.start, sample.time)
                let to = min(clip.end, next)
                guard to > from else { continue }
                spans.append(TempoSpan(start: cursor + (from - clip.start) / clip.speed, end: cursor + (to - clip.start) / clip.speed, sample: sample))
            }
            cursor += clip.duration
        }
        return spans
    }

    /// Ändert sich nur, wenn die Tonspuren oder Bilder neu zusammengesetzt werden müssen.
    var structure: ClipStructure {
        ClipStructure(clips: clips.map { ClipStructure.Part(url: $0.url, start: $0.start, end: $0.end, speed: $0.speed) },
                      voiceURL: voiceURL, voiceStart: voiceStart)
    }
}

struct ClipStructure: Equatable {
    struct Part: Equatable {
        let url: URL
        let start: Double
        let end: Double
        let speed: Double
    }
    let parts: [Part]
    let voiceURL: URL?
    let voiceStart: Double

    init(clips: [Part], voiceURL: URL?, voiceStart: Double) {
        self.parts = clips
        self.voiceURL = voiceURL
        self.voiceStart = voiceStart
    }
}
