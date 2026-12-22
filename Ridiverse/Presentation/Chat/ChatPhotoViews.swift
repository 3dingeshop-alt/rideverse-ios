import SwiftUI
import PhotosUI

struct ChatPhotoButton: View {
    let conversationId: String
    let onError: (String) -> Void
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    var body: some View {
        PhotosPicker(selection:$picked, matching:.images) {
            ZStack {
                if busy { ProgressView() } else { Image(systemName:"photo").foregroundColor(AppColor.accent) }
            }
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }.disabled(busy).accessibilityLabel(featureText("Foto senden · 7 Tage verfügbar", "Send photo · available for 7 days"))
        .onChange(of:picked) { item in
            guard let item else { return }; busy = true
            Task {
                defer { busy = false; picked = nil }
                do {
                    guard let raw = try await item.loadTransferable(type:Data.self), let image = UIImage(data:raw), let bytes = CreatePostSheet.downscaledJPEG(image,maxDimension:1280) else { throw URLError(.cannotDecodeContentData) }
                    try await ChatPhotoRepository.shared.send(bytes,conversationId:conversationId)
                } catch { onError(error.localizedDescription) }
            }
        }
    }
}
struct ChatPhotoBubble: View {
    let id: String
    let expiresAt: Int64
    @State private var bytes: Data?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.s) {
            if let bytes, let image = UIImage(data:bytes) {
                Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:240,maxHeight:300)
            } else if Double(expiresAt) <= Date().timeIntervalSince1970 * 1000 { Text(featureText("Foto abgelaufen", "Photo expired")) }
            else {
                Button {
                    busy = true
                    Task { defer { busy = false }; do { bytes = try await ChatPhotoRepository.shared.load(id:id) } catch { self.error = error.localizedDescription } }
                } label: { Label(featureText("Foto öffnen", "Open photo"), systemImage:"photo").frame(minHeight: 36).contentShape(Rectangle()) }.disabled(busy)
            }
            if busy { ProgressView() }
            if let error { Text(error).font(.caption) }
            Text(featureText("Serverkopie: 7 Tage", "Server copy: 7 days")).font(.caption2).foregroundColor(AppColor.textSecondary)
        }.padding(RVSpacing.m).background(AppColor.surface,in:RoundedRectangle(cornerRadius:RVRadius.m))
    }
}
