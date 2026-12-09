import SwiftUI

/// Zuschneide-Fenster für Profilbilder: mit zwei Fingern zoomen, mit einem verschieben; der runde Ausschnitt wird das
/// Profilbild. „Fertig“ liefert ein quadratisches Bild (800 px); der normale Upload (`updateAvatar`) bleibt unverändert.
/// Spiegel zu Android `AvatarCropDialog`.
struct AvatarCropView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onDone: (UIImage) -> Void

    @State private var zoom: CGFloat = 1
    @State private var committedZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    private func base(_ crop: CGFloat) -> CGFloat { crop / max(1, min(image.size.width, image.size.height)) }

    private func clamped(_ value: CGSize, zoom: CGFloat, crop: CGFloat) -> CGSize {
        let s = base(crop) * zoom
        let maxX = max(0, (image.size.width * s - crop) / 2)
        let maxY = max(0, (image.size.height * s - crop) / 2)
        return CGSize(width: min(max(value.width, -maxX), maxX), height: min(max(value.height, -maxY), maxY))
    }

    private func render(crop: CGFloat) -> UIImage {
        let output: CGFloat = 800, k = output / crop
        let s = base(crop) * zoom
        let dw = image.size.width * s, dh = image.size.height * s
        let rect = CGRect(x: ((crop - dw) / 2 + offset.width) * k, y: ((crop - dh) / 2 + offset.height) * k, width: dw * k, height: dh * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: output, height: output), format: format).image { _ in image.draw(in: rect) }
    }

    var body: some View {
        GeometryReader { proxy in
            // `DeviceSafeArea.top` fragt das Key-Window direkt ab (dieselbe Technik, die beim Profilbanner bereits
            // zuverlässig funktioniert) statt GeometryReader-`safeAreaInsets`, die in `fullScreenCover` laut
            // Rückmeldung nicht zuverlässig waren; dazu ein deutlicher Zusatzabstand.
            let topInset = DeviceSafeArea.top + 28
            let crop = max(1, min(proxy.size.width, proxy.size.height - 160 - topInset) - 32)
            VStack(spacing: 0) {
                HStack {
                    Button(featureText("Abbrechen", "Cancel")) { onCancel() }
                    Spacer()
                    Button(featureText("Fertig", "Done")) { onDone(render(crop: crop)) }.font(.headline).foregroundColor(AppColor.accent)
                }
                .padding(.horizontal)
                .padding(.top, topInset)
                .padding(.bottom, 12)
                Spacer(minLength: 0)
                ZStack {
                    Image(uiImage: image).resizable()
                        .frame(width: image.size.width * base(crop) * zoom, height: image.size.height * base(crop) * zoom)
                        .offset(offset)
                        .frame(width: crop, height: crop).clipped()
                    Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5).frame(width: crop, height: crop)
                }
                .frame(width: crop, height: crop)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { offset = clamped(CGSize(width: committedOffset.width + $0.translation.width, height: committedOffset.height + $0.translation.height), zoom: zoom, crop: crop) }
                        .onEnded { _ in committedOffset = offset }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in
                            zoom = min(max(committedZoom * value, 1), 6)
                            offset = clamped(offset, zoom: zoom, crop: crop)
                        }
                        .onEnded { _ in committedZoom = zoom; committedOffset = offset }
                )
                Spacer(minLength: 0)
                Text(featureText("Zum Zoomen zwei Finger nutzen, zum Verschieben ziehen.", "Pinch to zoom, drag to move."))
                    .font(.footnote).foregroundColor(.white.opacity(0.7)).padding()
            }
        }
        .foregroundColor(.white)
        .background(Color.black.ignoresSafeArea())
    }
}
