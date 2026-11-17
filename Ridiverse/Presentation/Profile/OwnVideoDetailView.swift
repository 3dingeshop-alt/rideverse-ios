import SwiftUI

struct OwnVideoDetailView: View {
    @State var video: ShortVideo
    @Environment(\.scenePhase) private var scenePhase
    @State private var active=false
    private let repo = FeedRepository()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if video.processingStatus == "ready", let url = URL(string: video.videoUrl) {
                ShortVideoPlayer(url: url, isActive: active && scenePhase == .active)
            } else {
                VStack(spacing: 14) {
                    if video.processingStatus != "failed" { ProgressView().tint(.white) }
                    Text(video.processingStatus == "review" ? featureText("Wartet auf menschliche Prüfung", "Waiting for human review") : video.processingStatus == "held" ? featureText("Von der Moderation zurückgehalten", "Held by moderation") : NSLocalizedString("upload_state_\(video.processingStatus)", comment: "Upload status"))
                    Text(video.caption).font(.footnote)
                }.foregroundColor(.white).padding()
            }
        }
        .navigationTitle(video.caption)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .onAppear {active=true}.onDisappear {active=false}
        .task {
            while !Task.isCancelled && video.processingStatus != "ready" && video.processingStatus != "failed" {
                if let current = try? await repo.getOwnVideoStatus(id:video.id) { video = current }
                if let local = VideoUploadStatus.shared.videos.first(where: { $0.id == video.id && $0.processingStatus == "ready" }), video.processingStatus != "ready" { video = local }
                try? await Task.sleep(nanoseconds: video.processingStatus == "review" || video.processingStatus == "held" ? 60_000_000_000 : 15_000_000_000)
            }
        }
    }
}
