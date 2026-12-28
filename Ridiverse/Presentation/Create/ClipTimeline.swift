import SwiftUI
import UIKit

/// Was auf der Zeitleiste gewählt ist.
enum StudioSelection: Equatable {
    case clip(UUID)
    case overlay(UUID)
}

/// Zeitleiste mit festem Abspielstrich in der Mitte: Wischen spult, zwei Finger zoomen, Antippen wählt, Griffe kürzen.
/// Gezeichnet wird nur, was gerade im Bild ist.
struct ClipTimeline: View {
    @ObservedObject var model: StudioModel
    @ObservedObject var clock: StudioClock
    @ObservedObject var thumbnails: ClipThumbnails
    @Binding var selection: StudioSelection?

    /// Punkte je Sekunde.
    @State private var scale: CGFloat = 60
    @State private var pinchBase: CGFloat?
    @State private var scrubBase: Double?
    @State private var clipBase: TimelineClip?
    @State private var overlayBase: CreateOverlay?
    @State private var timeBase = 0.0
    @State private var glide: Task<Void, Never>?

    private static let ruler: CGFloat = 18
    private static let clipHeight: CGFloat = 58
    private static let laneHeight: CGFloat = 24
    private static let gap: CGFloat = 5
    private static let grip: CGFloat = 16
    private static let lanes = 3

    init(model: StudioModel, selection: Binding<StudioSelection?>) {
        self.model = model
        clock = model.clock
        thumbnails = model.thumbnails
        _selection = selection
    }

    private var overlayLanes: Int { min(Self.lanes, model.project.overlays.count) }
    private var overlayTop: CGFloat { Self.ruler + Self.clipHeight + Self.gap }
    private var audioTop: CGFloat { overlayTop + CGFloat(overlayLanes) * (Self.laneHeight + Self.gap) }
    private var audioLanes: Int { (model.sound == nil ? 0 : 1) + (model.project.voiceURL == nil ? 0 : 1) }
    private var height: CGFloat { audioTop + CGFloat(audioLanes) * (Self.laneHeight + Self.gap) }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(&context, width: size.width) }
                    .contentShape(Rectangle())
                    .gesture(scrub)
                    .simultaneousGesture(zoom)
                    .onTapGesture { point in tap(point, width: width) }
                handles(width: width)
                Capsule().fill(Color.white)
                    .frame(width: 2.5, height: height - Self.ruler + 6)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .offset(x: width / 2 - 1.25, y: Self.ruler - 4)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(name: "timeline")
            .clipped()
        }
        .frame(height: height)
        .onDisappear { glide?.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(featureText("Zeitleiste", "Timeline"))
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat { width / 2 + CGFloat(time - clock.time) * scale }

    private func overlayRow(_ index: Int) -> CGFloat { overlayTop + CGFloat(index % Self.lanes) * (Self.laneHeight + Self.gap) }

    // MARK: Zeichnen

    private func draw(_ context: inout GraphicsContext, width: CGFloat) {
        drawRuler(&context, width: width)
        var cursor = 0.0
        for clip in model.project.clips {
            let frame = CGRect(x: x(cursor, width) + 1, y: Self.ruler, width: max(2, CGFloat(clip.duration) * scale - 2), height: Self.clipHeight)
            if frame.maxX > 0 && frame.minX < width { drawClip(clip, in: frame, width: width, context: context) }
            cursor += clip.duration
        }
        for (index, overlay) in model.project.overlays.enumerated() {
            let from = x(overlay.start, width)
            let to = x(overlay.end ?? model.duration, width)
            let frame = CGRect(x: from + 1, y: overlayRow(index), width: max(6, to - from - 2), height: Self.laneHeight)
            let isText = overlay.frames.isEmpty
            bar(frame, title: isText ? overlay.text : "Sticker", icon: isText ? "textformat" : "face.smiling",
                color: isText ? AppColor.accent : AppColor.heart, selected: selection == .overlay(overlay.id), width: width, context: context)
        }
        var row = audioTop
        if let sound = model.sound {
            let frame = CGRect(x: x(0, width) + 1, y: row, width: max(6, CGFloat(model.duration) * scale - 2), height: Self.laneHeight)
            bar(frame, title: sound.title, icon: "music.note", color: AppColor.pulse, selected: false, width: width, context: context)
            row += Self.laneHeight + Self.gap
        }
        if model.project.voiceURL != nil {
            let start = model.project.voiceStart
            let end = min(model.duration, start + model.project.voiceDuration)
            let frame = CGRect(x: x(start, width) + 1, y: row, width: max(6, CGFloat(end - start) * scale - 2), height: Self.laneHeight)
            bar(frame, title: featureText("Stimme", "Voice"), icon: "mic.fill", color: AppColor.signal, selected: false, width: width, context: context)
        }
    }

    private func drawRuler(_ context: inout GraphicsContext, width: CGFloat) {
        let steps: [Double] = [0.5, 1, 2, 5, 10, 20, 30]
        let step = steps.first { CGFloat($0) * scale >= 54 } ?? 60
        var mark = max(0, (clock.time - Double(width / 2 / scale)) / step).rounded(.down) * step
        let last = min(model.duration, clock.time + Double(width / 2 / scale))
        while mark <= last {
            let label = step < 1 && mark.truncatingRemainder(dividingBy: 1) != 0 ? "·" : StudioTime.short(mark)
            context.draw(Text(label).font(.system(size: 9, weight: .medium).monospacedDigit()).foregroundColor(Color.white.opacity(0.5)),
                         at: CGPoint(x: x(mark, width), y: 6))
            mark += step
        }
    }

    private func drawClip(_ clip: TimelineClip, in frame: CGRect, width: CGFloat, context: GraphicsContext) {
        let shape = Path(roundedRect: frame, cornerRadius: RVRadius.s)
        var inside = context
        inside.clip(to: shape)
        inside.fill(shape, with: .color(Color(white: 0.2)))
        let cell: CGFloat = 40
        let first = max(0, Int((-frame.minX / cell).rounded(.down)))
        let last = Int(((min(width, frame.maxX) - frame.minX) / cell).rounded(.up))
        if first < last {
            for index in first..<last {
                let second = clip.start + Double((CGFloat(index) + 0.5) * cell / scale) * clip.speed
                guard let image = thumbnails.image(clip.url, at: min(clip.end, second)), image.size.width > 0, image.size.height > 0 else { continue }
                let slot = CGRect(x: frame.minX + CGFloat(index) * cell, y: frame.minY, width: cell, height: frame.height)
                let fill = max(slot.width / image.size.width, slot.height / image.size.height)
                let size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
                var tile = inside
                tile.clip(to: Path(slot))
                tile.draw(Image(uiImage: image), in: CGRect(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2, width: size.width, height: size.height))
            }
        }
        if clip.speed != 1 {
            let badge = CGRect(x: max(frame.minX, 0) + 5, y: frame.maxY - 19, width: 36, height: 14)
            inside.fill(Path(roundedRect: badge, cornerRadius: 4), with: .color(Color.black.opacity(0.65)))
            inside.draw(Text(StudioTime.speed(clip.speed)).font(.system(size: 9, weight: .bold)).foregroundColor(.white), at: CGPoint(x: badge.midX, y: badge.midY))
        }
        if selection == .clip(clip.id) { context.stroke(shape, with: .color(.white), lineWidth: 2.5) }
    }

    private func bar(_ frame: CGRect, title: String, icon: String, color: Color, selected: Bool, width: CGFloat, context: GraphicsContext) {
        guard frame.maxX > 0, frame.minX < width else { return }
        let shape = Path(roundedRect: frame, cornerRadius: 6)
        var inside = context
        inside.clip(to: shape)
        inside.fill(shape, with: .color(color.opacity(0.35)))
        inside.fill(Path(CGRect(x: frame.minX, y: frame.minY, width: 3, height: frame.height)), with: .color(color))
        let label = Text(Image(systemName: icon)).font(.system(size: 9, weight: .bold)) + Text("  " + title).font(.system(size: 10, weight: .semibold))
        inside.draw(label.foregroundColor(.white), at: CGPoint(x: max(frame.minX, 0) + 9, y: frame.midY), anchor: .leading)
        if selected { context.stroke(shape, with: .color(.white), lineWidth: 2) }
    }

    // MARK: Griffe

    @ViewBuilder private func handles(width: CGFloat) -> some View {
        switch selection {
        case .clip(let id):
            if let clip = model.project.clips.first(where: { $0.id == id }) {
                let start = model.project.startTime(of: id)
                let left = x(start, width)
                let right = x(start + clip.duration, width)
                grip(at: left - Self.grip, top: Self.ruler, height: Self.clipHeight, icon: "chevron.compact.left", label: featureText("Anfang kürzen", "Trim start"))
                    .highPriorityGesture(clipDrag(clip, start: true))
                grip(at: right, top: Self.ruler, height: Self.clipHeight, icon: "chevron.compact.right", label: featureText("Ende kürzen", "Trim end"))
                    .highPriorityGesture(clipDrag(clip, start: false))
            }
        case .overlay(let id):
            if let index = model.project.overlays.firstIndex(where: { $0.id == id }) {
                let overlay = model.project.overlays[index]
                let left = x(overlay.start, width)
                let right = x(overlay.end ?? model.duration, width)
                grip(at: left - Self.grip, top: overlayRow(index), height: Self.laneHeight, icon: "chevron.compact.left", label: featureText("Beginn ändern", "Change start"))
                    .highPriorityGesture(overlayDrag(overlay, start: true))
                grip(at: right, top: overlayRow(index), height: Self.laneHeight, icon: "chevron.compact.right", label: featureText("Ende ändern", "Change end"))
                    .highPriorityGesture(overlayDrag(overlay, start: false))
            }
        case nil:
            EmptyView()
        }
    }

    private func grip(at x: CGFloat, top: CGFloat, height: CGFloat, icon: String, label: String) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white)
            .frame(width: Self.grip, height: height)
            .overlay(Image(systemName: icon).font(.system(size: 13, weight: .heavy)).foregroundColor(.black))
            // Größere Greiffläche als das sichtbare Stück.
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .offset(x: x - 10, y: top)
            .accessibilityLabel(label)
    }

    private func clipDrag(_ clip: TimelineClip, start: Bool) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("timeline"))
            .onChanged { value in
                if clipBase == nil {
                    glide?.cancel()
                    clipBase = clip
                    timeBase = clock.time
                    RVHaptic.light()
                }
                guard let base = clipBase else { return }
                let seconds = Double(value.translation.width / scale)
                if start { model.trimStart(base, by: seconds, baseTime: timeBase) } else { model.trimEnd(base, by: seconds) }
            }
            .onEnded { _ in
                clipBase = nil
                model.endAdjusting()
            }
    }

    private func overlayDrag(_ overlay: CreateOverlay, start: Bool) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("timeline"))
            .onChanged { value in
                if overlayBase == nil {
                    glide?.cancel()
                    overlayBase = overlay
                    RVHaptic.light()
                }
                guard let base = overlayBase else { return }
                let seconds = Double(value.translation.width / scale)
                let total = model.duration
                model.adjust { project in
                    guard let index = project.overlays.firstIndex(where: { $0.id == base.id }) else { return }
                    let end = base.end ?? total
                    if start {
                        project.overlays[index].start = max(0, min(base.start + seconds, end - ClipProject.minimumOverlay))
                    } else {
                        let next = max(base.start + ClipProject.minimumOverlay, end + seconds)
                        project.overlays[index].end = next >= total - 0.05 ? nil : next
                    }
                }
            }
            .onEnded { _ in
                overlayBase = nil
                model.endAdjusting()
            }
    }

    // MARK: Spulen, Zoomen, Wählen

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if scrubBase == nil {
                    glide?.cancel()
                    model.pause()
                    scrubBase = clock.time
                }
                guard pinchBase == nil, let base = scrubBase else { return }
                model.seek(to: base - Double(value.translation.width / scale))
            }
            .onEnded { value in
                guard let base = scrubBase else { return }
                scrubBase = nil
                guard pinchBase == nil else { return }
                coast(to: base - Double(value.predictedEndTranslation.width / scale))
            }
    }

    /// Läuft nach dem Loslassen weich aus.
    private func coast(to target: Double) {
        guard abs(target - clock.time) > 0.15 else { return }
        glide = Task { @MainActor in
            for _ in 0..<40 {
                let rest = target - clock.time
                if abs(rest) < 0.02 { return }
                model.seek(to: clock.time + rest * 0.16)
                do { try await Task.sleep(nanoseconds: 16_000_000) } catch { return }
                if model.isPlaying { return }
            }
        }
    }

    private var zoom: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchBase == nil { pinchBase = scale }
                scale = min(240, max(12, (pinchBase ?? scale) * value))
            }
            .onEnded { _ in pinchBase = nil }
    }

    private func tap(_ point: CGPoint, width: CGFloat) {
        let time = clock.time + Double((point.x - width / 2) / scale)
        RVHaptic.light()
        if point.y >= overlayTop - Self.gap / 2 {
            let lane = Int((point.y - overlayTop) / (Self.laneHeight + Self.gap))
            selection = nil
            guard point.y < audioTop else { return }
            for (index, overlay) in model.project.overlays.enumerated() where index % Self.lanes == lane {
                if time >= overlay.start && time <= (overlay.end ?? model.duration) { selection = .overlay(overlay.id) }
            }
            return
        }
        guard time >= 0, time <= model.duration, let hit = model.project.clip(at: time) else { selection = nil; return }
        let id = model.project.clips[hit.index].id
        selection = selection == .clip(id) ? nil : .clip(id)
    }
}

/// Zeitangaben in der Bearbeitung.
enum StudioTime {
    static func short(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    static func exact(_ seconds: Double) -> String {
        let tenths = max(0, Int((seconds * 10).rounded(.down)))
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }

    static func speed(_ value: Double) -> String {
        let text = value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
        return featureText(text.replacingOccurrences(of: ".", with: ","), text) + "×"
    }
}
