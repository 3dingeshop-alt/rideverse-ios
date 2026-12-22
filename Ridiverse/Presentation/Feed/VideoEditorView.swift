import SwiftUI
import AVKit
import CoreImage

/// Filter des Video-Editors (V2). Vorschau und Export nutzen dieselbe Berechnung (`apply`). Spiegel zu Android `VideoFilter`.
enum VideoFilter: String, CaseIterable, Identifiable {
    case none, mono, warm, cool, vivid
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return featureText("Original", "Original")
        case .mono: return featureText("Schwarz-Weiß", "Mono")
        case .warm: return featureText("Warm", "Warm")
        case .cool: return featureText("Kalt", "Cool")
        case .vivid: return featureText("Kräftig", "Vivid")
        }
    }

    private func matrix(_ image: CIImage, r: CGFloat, b: CGFloat) -> CIImage {
        let filter = CIFilter(name: "CIColorMatrix")!
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: r, y: 0, z: 0, w: 0), forKey: "inputRVector")
        filter.setValue(CIVector(x: 0, y: 1, z: 0, w: 0), forKey: "inputGVector")
        filter.setValue(CIVector(x: 0, y: 0, z: b, w: 0), forKey: "inputBVector")
        return filter.outputImage ?? image
    }

    func apply(_ image: CIImage) -> CIImage {
        switch self {
        case .none: return image
        case .mono: return image.applyingFilter("CIPhotoEffectMono")
        case .warm: return matrix(image, r: 1.12, b: 0.9)
        case .cool: return matrix(image, r: 0.92, b: 1.12)
        case .vivid: return image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.3, kCIInputContrastKey: 1.1])
        }
    }

    /// Videokomposition für Vorschau und Export; `nil` ohne Filter.
    func composition(for asset: AVAsset) -> AVVideoComposition? {
        guard self != .none else { return nil }
        return AVMutableVideoComposition(asset: asset, applyingCIFiltersWithHandler: { request in
            let output = self.apply(request.sourceImage.clampedToExtent()).cropped(to: request.sourceImage.extent)
            request.finish(with: output, context: nil)
        })
    }
}

/// Einstellungen des Video-Editors: Ausschnitt (Sekunden), Tempo, Filter.
struct VideoEdit {
    var start: Double
    var end: Double
    var speed: Double = 1
    var filter: VideoFilter = .none
    var soundURL: URL? = nil
    /// Lautstärke des Videotons; ohne Angabe an, außer es ist ein Sound gewählt. 0 lässt die Spur weg.
    var micVolume: Double? = nil
    var soundVolume: Double = 1
}

/// Schalter für den Video-Editor im Erstellen-Dialog; aus, bis der Inhaber ihn freigibt.
let videoEditorEnabled = true

enum VideoEditorError: Error { case noVideoTrack, exportFailed }

enum VideoEditor {
    /// Rendert die Bearbeitung in eine neue Datei (Höchstqualität). Wirft bei einem Fehler; der Aufrufer behält das Original.
    /// Danach läuft der normale Upload mit seiner Komprimierung (`VideoPreparation.compressToMP4`).
    static func export(url: URL, edit: VideoEdit) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else { throw VideoEditorError.noVideoTrack }
        let composition = AVMutableComposition()
        let range = CMTimeRange(start: CMTime(seconds: edit.start, preferredTimescale: 600), end: CMTime(seconds: edit.end, preferredTimescale: 600))
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw VideoEditorError.exportFailed }
        try video.insertTimeRange(range, of: sourceVideo, at: .zero)
        video.preferredTransform = try await sourceVideo.load(.preferredTransform)
        let micVolume = edit.micVolume ?? (edit.soundURL == nil ? 1 : 0)
        var parameterList: [AVMutableAudioMixInputParameters] = []
        if micVolume > 0, let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first,
           let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try audio.insertTimeRange(range, of: sourceAudio, at: .zero)
            let parameters = AVMutableAudioMixInputParameters(track: audio)
            parameters.setVolume(Float(micVolume), at: .zero)
            parameterList.append(parameters)
        }
        if edit.speed != 1 {
            composition.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: CMTimeMultiplyByFloat64(range.duration, multiplier: 1 / edit.speed))
        }
        if let soundURL=edit.soundURL {
            let musicAsset=AVURLAsset(url:soundURL)
            if let source=try await musicAsset.loadTracks(withMediaType:.audio).first,
               let track=composition.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid) {
                let duration=try await musicAsset.load(.duration)
                guard duration.seconds.isFinite, duration.seconds > 0 else { throw VideoEditorError.exportFailed }
                let targetDuration = composition.duration
                var cursor = CMTime.zero
                while CMTimeCompare(cursor, targetDuration) < 0 {
                    let part = CMTimeMinimum(duration, CMTimeSubtract(targetDuration, cursor))
                    try track.insertTimeRange(CMTimeRange(start:.zero,duration:part),of:source,at:cursor)
                    cursor = CMTimeAdd(cursor, part)
                }
                let parameters=AVMutableAudioMixInputParameters(track:track);parameters.setVolume(Float(edit.soundVolume),at:.zero)
                parameterList.append(parameters)
            }
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw VideoEditorError.exportFailed }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("edited-\(UUID().uuidString).mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        session.videoComposition = edit.filter.composition(for: composition)
        if !parameterList.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = parameterList
            session.audioMix = mix
        }
        await session.export()
        guard session.status == .completed else { throw VideoEditorError.exportFailed }
        return output
    }
}

/// Video-Editor (V2, wie bei TikTok in klein): Ausschnitt, Tempo (0,5×–2×) und Filter mit Live-Vorschau.
/// „Fertig“ rendert die Datei auf dem Gerät; erst danach geht sie in den normalen Upload. Reine Bearbeitung –
/// Upload, Kontingente und Veröffentlichung bleiben im `CreatePostSheet` und auf dem Server. Spiegel zu Android `VideoEditorDialog`.
struct VideoEditorView: View {
    let url: URL
    let onCancel: () -> Void
    let onDone: (URL) -> Void

    @State private var duration: Double = 0
    @State private var start: Double = 0
    @State private var end: Double = 1
    @State private var speed: Double = 1
    @State private var filter: VideoFilter = .none
    @State private var player = AVPlayer()
    @State private var exporting = false
    @State private var failed = false
    @State private var observer: Any?
    @State private var showSounds = false
    @State private var soundURL: URL?
    @State private var soundTitle = ""
    @State private var position: Double = 0
    @State private var scrubbing = false
    @State private var muted = false

    private func time(_ seconds: Double) -> String { String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(featureText("Abbrechen", "Cancel")) { onCancel() }.font(.body).frame(minWidth: 44, minHeight: 44).disabled(exporting)
                Spacer()
                Button(featureText("Fertig", "Done")) { Task { await export() } }
                    .frame(minWidth: 44, minHeight: 44)
                    .font(.headline).foregroundColor(exporting || duration <= 0 || end - start < 1 ? AppColor.textSecondary : AppColor.accent)
                    .disabled(exporting || duration <= 0 || end - start < 1)
            }
            .padding()
            if exporting {
                HStack(spacing: RVSpacing.s) {
                    ProgressView().tint(AppColor.accent)
                    Text(featureText("Video wird gerendert …", "Rendering video …")).font(.footnote)
                }
                .padding(.horizontal)
            }
            GeometryReader { geometry in
                ScrollView {
            VideoPlayer(player: player).frame(height: min(420, max(160, geometry.size.height * 0.55)))
            VStack(alignment: .leading, spacing: 10) {
                if failed { Text(featureText("Das Video konnte nicht bearbeitet werden. Du kannst das Original verwenden.", "The video could not be edited. You can use the original.")).font(.footnote).foregroundColor(AppColor.error) }
                HStack {
                    Text("\(featureText("Ausschnitt", "Trim")) \(time(start)) – \(time(end))")
                    Spacer()
                    Text(featureText("Ergebnis ", "Result ") + time(max(0, end - start) / speed))
                        .foregroundColor(AppColor.textSecondary)
                }
                .font(.footnote.weight(.semibold).monospacedDigit())
                if duration > 0 {
                    TrimBar(url: url, duration: duration, start: $start, end: $end, position: position,
                            onScrub: { value in
                                scrubbing = true
                                player.pause()
                                player.seek(to: CMTime(seconds: value, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                            },
                            onScrubEnd: { scrubbing = false; seek() })
                }
                Text(featureText("Tempo", "Speed")).font(.footnote.weight(.semibold))
                HStack(spacing: RVSpacing.s) {
                    ForEach([(0.5, "0,5×"), (1.0, "1×"), (1.5, "1,5×"), (2.0, "2×")], id: \.0) { value, label in
                        RidiverseChip(title: label, isSelected: speed == value, onDark: false, large: true) { if !exporting { speed = value } }
                    }
                }
                Text(featureText("Ton", "Audio")).font(.footnote.weight(.semibold))
                if soundURL == nil {
                    Toggle(featureText("Originalton stumm", "Mute original audio"), isOn: $muted)
                        .font(.body).tint(AppColor.accent)
                }
                Button(featureText("Sound hinzufügen", "Add sound")) { player.pause();showSounds=true }
                    .font(.body.weight(.semibold)).frame(minHeight: 44)
                if soundURL != nil {
                    Text(soundTitle).font(.caption)
                    Text(featureText("Der gewählte Sound ersetzt den Originalton.", "The selected sound replaces the original audio.")).font(.caption)
                    Button(featureText("Sound entfernen", "Remove sound")) { soundURL=nil;soundTitle="" }
                        .font(.body.weight(.semibold)).frame(minHeight: 44)
                }
                Text(featureText("Filter", "Filter")).font(.footnote.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RVSpacing.s) {
                        ForEach(VideoFilter.allCases) { item in
                            RidiverseChip(title: item.title, isSelected: filter == item, onDark: false, large: true) { if !exporting { filter = item } }
                        }
                    }
                }
            }
            .padding()
            .disabled(exporting)
                }
            }
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
        // Der Editor ist immer schwarz: Theme-Farben (Chips, Texte) müssen in jedem Systemmodus die dunkle Variante nutzen.
        .environment(\.colorScheme, .dark)
        .task {
            let asset = AVURLAsset(url: url)
            let seconds = (try? await asset.load(.duration).seconds) ?? 0
            duration = seconds.isFinite ? seconds : 0
            end = max(1, duration)
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            applyPreview()
            player.play()
            // Vorschau läuft im Ausschnitt in einer Schleife.
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { current in
                if scrubbing { return }
                position = current.seconds
                if current.seconds >= end || current.seconds < start - 0.5 { seek() }
            }
        }
        .onChange(of: muted) { value in player.isMuted = value }
        .onChange(of: speed) { _ in applyPreview() }
        .onChange(of: filter) { _ in applyPreview() }
        .onDisappear {
            player.pause()
            if let observer { player.removeTimeObserver(observer) }
        }
        // Quellenangabe (soundSourceVideoId u. a.) wird hier bewusst nicht weitergereicht: Dieser Schneiden-Schritt
        // ersetzt direkt die Tonspur des Clips, unabhängig von der äußeren Sound-Auswahl des Erstellen-Schritts.
        .sheet(isPresented:$showSounds) { VideoSoundPicker { url,title,_,_,_ in soundURL=url;soundTitle=title } }
    }

    private func seek() {
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.rate = Float(speed)
    }

    private func applyPreview() {
        if let item = player.currentItem { item.videoComposition = filter.composition(for: item.asset) }
        player.rate = Float(speed)
    }

    private func export() async {
        exporting = true; failed = false
        RVHaptic.light()
        player.pause()
        do { onDone(try await VideoEditor.export(url: url, edit: VideoEdit(start: start, end: end, speed: speed, filter: filter, soundURL: soundURL, micVolume: muted && soundURL == nil ? 0 : nil))) }
        catch { failed = true; player.play() }
        exporting = false
    }
}
