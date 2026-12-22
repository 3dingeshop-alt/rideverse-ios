import SwiftUI

/// Bannerausschnitt wählen: zoomen und verschieben. Der Rahmen hat das Format des Banners im Profil.
struct BannerCropView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onDone: (UIImage) -> Void

    static let outputSize = CGSize(width: 1200, height: 630)

    @State private var zoom: CGFloat = 1
    @State private var committedZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    private func crop(_ width: CGFloat) -> CGSize { CGSize(width: width, height: width * Self.outputSize.height / Self.outputSize.width) }

    /// Maßstab, bei dem das Bild den Rahmen gerade ausfüllt.
    private func base(_ frame: CGSize) -> CGFloat { max(frame.width / max(1, image.size.width), frame.height / max(1, image.size.height)) }

    private func clamped(_ value: CGSize, frame: CGSize) -> CGSize {
        let s = base(frame) * zoom
        let maxX = max(0, (image.size.width * s - frame.width) / 2)
        let maxY = max(0, (image.size.height * s - frame.height) / 2)
        return CGSize(width: min(max(value.width, -maxX), maxX), height: min(max(value.height, -maxY), maxY))
    }

    private func render(frame: CGSize) -> UIImage {
        let k: CGFloat = Self.outputSize.width / frame.width
        let s = base(frame) * zoom
        let dw = image.size.width * s, dh = image.size.height * s
        let rect = CGRect(x: ((frame.width - dw) / 2 + offset.width) * k, y: ((frame.height - dh) / 2 + offset.height) * k, width: dw * k, height: dh * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: Self.outputSize, format: format).image { _ in image.draw(in: rect) }
    }

    var body: some View {
        GeometryReader { proxy in
            let frame = crop(max(1, proxy.size.width - RVSpacing.xxxl))
            VStack(spacing: RVSpacing.l) {
                HStack {
                    Button(featureText("Abbrechen", "Cancel")) { onCancel() }
                    Spacer()
                    Button(featureText("Fertig", "Done")) { onDone(render(frame: frame)) }.font(.headline).foregroundColor(AppColor.accent)
                }
                .padding(.horizontal, RVSpacing.l)
                .padding(.top, DeviceSafeArea.top + RVSpacing.xl)
                Spacer(minLength: 0)
                ZStack {
                    Image(uiImage: image).resizable()
                        .frame(width: image.size.width * base(frame) * zoom, height: image.size.height * base(frame) * zoom)
                        .offset(offset)
                        .frame(width: frame.width, height: frame.height).clipped()
                    Rectangle().stroke(Color.white.opacity(0.9), lineWidth: 1.5).frame(width: frame.width, height: frame.height)
                }
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { offset = clamped(CGSize(width: committedOffset.width + $0.translation.width, height: committedOffset.height + $0.translation.height), frame: frame) }
                        .onEnded { _ in committedOffset = offset }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            zoom = min(max(committedZoom * value, 1), 6)
                            offset = clamped(offset, frame: frame)
                        }
                        .onEnded { _ in committedZoom = zoom; committedOffset = offset }
                )
                Spacer(minLength: 0)
                Text(featureText("Zum Zoomen zwei Finger nutzen, zum Verschieben ziehen.", "Pinch to zoom, drag to move."))
                    .font(.footnote).foregroundColor(.white.opacity(0.7)).padding()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
    }
}
