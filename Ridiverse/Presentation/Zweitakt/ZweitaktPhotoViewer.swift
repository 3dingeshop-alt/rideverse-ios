import SwiftUI

/// Fotos eines Treffens groß ansehen: wischen zum Blättern, zwei Finger zum Vergrößern.
struct ZweitaktPhotoViewer: View {
    let urls: [String]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, value in
                    ZoomablePhoto(url: URL(string: value)).tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: urls.count > 1 ? .automatic : .never))
            .ignoresSafeArea()
            RVIconButton(icon: "xmark", label: featureText("Schließen", "Close")) { dismiss() }
                .padding(RVSpacing.l)
        }
    }
}

private struct ZoomablePhoto: View {
    let url: URL?
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        Group {
            if let url {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() } else { ProgressView().tint(.white) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(min(4, max(1, scale * pinch)))
        .gesture(MagnificationGesture()
            .updating($pinch) { value, state, _ in state = value }
            .onEnded { scale = min(4, max(1, scale * $0)) })
        .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5 } }
    }
}
