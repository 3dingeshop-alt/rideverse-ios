import SwiftUI
import AVFoundation
import UIKit

/// Schneideleiste mit Vorschaubildern und zwei Griffen. Zeigt nur an und meldet die Grenzen; geschnitten wird im `VideoEditor`.
struct TrimBar: View {
    let url: URL
    let duration: Double
    @Binding var start: Double
    @Binding var end: Double
    /// Aktuelle Abspielposition in Sekunden.
    let position: Double
    /// Während des Ziehens: die Stelle, die die Vorschau zeigen soll.
    let onScrub: (Double) -> Void
    let onScrubEnd: () -> Void

    @State private var frames: [UIImage] = []
    private let handle: CGFloat = 18
    private let height: CGFloat = 56

    var body: some View {
        GeometryReader { proxy in
            let inner = max(1, proxy.size.width - handle * 2)
            let total = max(0.1, duration)
            let left = handle + CGFloat(start / total) * inner
            let right = handle + CGFloat(min(end, total) / total) * inner
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(frames.indices, id: \.self) { index in
                        Image(uiImage: frames[index]).resizable().scaledToFill()
                            .frame(width: inner / CGFloat(max(1, frames.count)), height: height)
                            .clipped()
                    }
                }
                .frame(width: inner, height: height, alignment: .leading)
                .background(Color.gray.opacity(0.3))
                .offset(x: handle)
                .allowsHitTesting(false)

                Color.black.opacity(0.65).frame(width: max(0, left - handle), height: height).offset(x: handle)
                Color.black.opacity(0.65).frame(width: max(0, handle + inner - right), height: height).offset(x: right)

                RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous)
                    .stroke(AppColor.pulse, lineWidth: 3)
                    .frame(width: max(0, right - left), height: height)
                    .offset(x: left)

                if position >= start && position <= end {
                    Capsule().fill(Color.white).frame(width: 3, height: height)
                        .offset(x: handle + CGFloat(position / total) * inner - 1.5)
                }

                grip("chevron.compact.left")
                    .offset(x: left - handle)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim"))
                        .onChanged { value in
                            let time = Double((value.location.x - handle / 2) / inner) * total
                            start = max(0, min(time, end - 1))
                            onScrub(start)
                        }
                        .onEnded { _ in onScrubEnd() })
                    .accessibilityLabel(featureText("Anfang", "Start"))
                    .accessibilityValue("\(Int(start)) s")
                    .accessibilityAdjustableAction { direction in
                        start = max(0, min(start + (direction == .increment ? 1 : -1), end - 1))
                        onScrubEnd()
                    }

                grip("chevron.compact.right")
                    .offset(x: right)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim"))
                        .onChanged { value in
                            let time = Double((value.location.x - handle * 1.5) / inner) * total
                            end = min(total, max(time, start + 1))
                            onScrub(end)
                        }
                        .onEnded { _ in onScrubEnd() })
                    .accessibilityLabel(featureText("Ende", "End"))
                    .accessibilityValue("\(Int(end)) s")
                    .accessibilityAdjustableAction { direction in
                        end = min(total, max(end + (direction == .increment ? 1 : -1), start + 1))
                        onScrubEnd()
                    }
            }
            .coordinateSpace(name: "trim")
        }
        .frame(height: height)
        .task(id: url) { await loadFrames() }
    }

    private func grip(_ icon: String) -> some View {
        RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous)
            .fill(AppColor.pulse)
            .frame(width: handle, height: height)
            .overlay(Image(systemName: icon).font(.headline.weight(.heavy)).foregroundColor(AppColor.onBrand))
            .contentShape(Rectangle().inset(by: -10))
    }

    private func loadFrames() async {
        frames = []
        let asset = AVURLAsset(url: url)
        guard let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 else { return }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        let count = 8
        for index in 0..<count {
            if Task.isCancelled { return }
            let time = CMTime(seconds: seconds * (Double(index) + 0.5) / Double(count), preferredTimescale: 600)
            let image = await Task.detached(priority: .userInitiated) {
                (try? generator.copyCGImage(at: time, actualTime: nil)).map { UIImage(cgImage: $0) }
            }.value
            if let image { frames.append(image) }
        }
    }
}
