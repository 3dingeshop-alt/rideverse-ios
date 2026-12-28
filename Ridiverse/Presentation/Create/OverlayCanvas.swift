import SwiftUI
import UIKit

/// Texte, Sticker und Tempo über der Vorschau: ziehen, zwei Finger für Größe und Drehung.
struct OverlayCanvas: View {
    @ObservedObject var model: StudioModel
    @ObservedObject var clock: StudioClock
    @Binding var selection: StudioSelection?
    let frame: CGRect
    let onEditText: (CreateOverlay) -> Void
    let onTempo: () -> Void

    @ObservedObject private var tempoLook = RideStickerLook.shared
    @State private var baseScale: CGFloat?
    @State private var baseRotation: Double?
    @State private var grabOffset: CGSize?
    @State private var centered = false

    init(model: StudioModel, selection: Binding<StudioSelection?>, frame: CGRect,
         onEditText: @escaping (CreateOverlay) -> Void, onTempo: @escaping () -> Void) {
        self.model = model
        clock = model.clock
        _selection = selection
        self.frame = frame
        self.onEditText = onEditText
        self.onTempo = onTempo
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if centered {
                Rectangle().fill(AppColor.pulse).frame(width: 1, height: frame.height).offset(x: frame.midX, y: frame.minY)
            }
            ForEach(model.project.overlays.filter { isShown($0) }) { item($0) }
            if let sample = currentTempo {
                RideStickerBadge(sample: sample)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTempo)
                    .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("canvas")).onChanged { tempoLook.position = place($0.location) })
                    .position(point(tempoLook.position))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Der gewählte Text bleibt sichtbar, auch wenn die Abspielstelle außerhalb liegt.
    private func isShown(_ overlay: CreateOverlay) -> Bool {
        !model.isVideo || selection == .overlay(overlay.id) || overlay.isVisible(at: clock.time)
    }

    private var currentTempo: RideStickerSample? {
        guard model.project.hasTempo else { return nil }
        return model.project.tempoSpans.first { clock.time >= $0.start && clock.time < $0.end }?.sample
    }

    private func point(_ position: CGPoint) -> CGPoint {
        CGPoint(x: frame.minX + position.x * frame.width, y: frame.minY + position.y * frame.height)
    }

    private func place(_ location: CGPoint) -> CGPoint {
        CGPoint(x: min(1, max(0, (location.x - frame.minX) / max(1, frame.width))),
                y: min(1, max(0, (location.y - frame.minY) / max(1, frame.height))))
    }

    @ViewBuilder private func content(_ overlay: CreateOverlay) -> some View {
        if let image = overlay.preview {
            StickerImage(image: image)
                .frame(width: frame.width * overlay.scale, height: frame.width * overlay.scale * overlay.aspect)
        } else {
            let size = frame.width * overlay.scale
            Text(overlay.text)
                .font(.system(size: size, weight: .heavy))
                .foregroundColor(Color(uiColor: overlay.boxed ? overlay.color.contrast : overlay.color.uiColor))
                .multilineTextAlignment(.center)
                .shadow(color: overlay.boxed ? .clear : (overlay.color == .black ? Color.white : Color.black).opacity(0.85), radius: 4)
                .padding(overlay.boxed ? size * 0.3 : 0)
                .background(overlay.boxed ? Color(uiColor: overlay.color.uiColor) : Color.clear, in: RoundedRectangle(cornerRadius: size * 0.25))
                .frame(maxWidth: frame.width * 0.9)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func item(_ overlay: CreateOverlay) -> some View {
        let isSelected = selection == .overlay(overlay.id)
        return content(overlay)
            .padding(RVSpacing.s)
            .contentShape(Rectangle())
            .overlay {
                if isSelected { RoundedRectangle(cornerRadius: RVRadius.s).stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [7, 5])) }
            }
            .rotationEffect(.radians(overlay.rotation))
            .position(point(overlay.position))
            .onTapGesture {
                if isSelected && overlay.preview == nil { onEditText(overlay) }
                selection = .overlay(overlay.id)
            }
            .gesture(move(overlay))
            .simultaneousGesture(resize(overlay))
            .simultaneousGesture(rotate(overlay))
    }

    private func move(_ overlay: CreateOverlay) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("canvas"))
            .onChanged { value in
                let center = point(overlay.position)
                if grabOffset == nil {
                    grabOffset = CGSize(width: value.startLocation.x - center.x, height: value.startLocation.y - center.y)
                    selection = .overlay(overlay.id)
                }
                let grab = grabOffset ?? .zero
                var next = place(CGPoint(x: value.location.x - grab.width, y: value.location.y - grab.height))
                // Rastet in der Mitte ein.
                let middle = abs(next.x - 0.5) < 0.02
                if middle { next.x = 0.5 }
                if middle != centered { centered = middle; if middle { RVHaptic.light() } }
                update(overlay.id) { $0.position = next }
            }
            .onEnded { _ in
                grabOffset = nil
                centered = false
                model.endAdjusting()
            }
    }

    private func resize(_ overlay: CreateOverlay) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if baseScale == nil { baseScale = overlay.scale; selection = .overlay(overlay.id) }
                let wanted = (baseScale ?? overlay.scale) * value
                update(overlay.id) { $0.scale = $0.preview == nil ? min(0.25, max(0.03, wanted)) : min(0.95, max(0.08, wanted)) }
            }
            .onEnded { _ in baseScale = nil; model.endAdjusting() }
    }

    private func rotate(_ overlay: CreateOverlay) -> some Gesture {
        RotationGesture()
            .onChanged { value in
                if baseRotation == nil { baseRotation = overlay.rotation }
                update(overlay.id) { $0.rotation = (baseRotation ?? overlay.rotation) + value.radians }
            }
            .onEnded { _ in baseRotation = nil; model.endAdjusting() }
    }

    private func update(_ id: UUID, _ change: (inout CreateOverlay) -> Void) {
        model.adjust { project in
            guard let index = project.overlays.firstIndex(where: { $0.id == id }) else { return }
            change(&project.overlays[index])
        }
    }
}
