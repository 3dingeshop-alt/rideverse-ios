import SwiftUI
import FirebaseFunctions

struct OwnVideoDetailView: View {
    @State var video: ShortVideo
    @Environment(\.scenePhase) private var scenePhase
    @State private var active=false
    @State private var rechecking=false
    @State private var recheckError:String?
    private let repo = FeedRepository()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if video.processingStatus == "ready", let url = URL(string: video.videoUrl) {
                ShortVideoPlayer(url: url, isActive: active && scenePhase == .active)
            } else {
                VStack(spacing: 14) {
                    if video.processingStatus != "failed" && video.processingStatus != "no_vehicle" { ProgressView().tint(.white) }
                    Text(video.processingStatus == "review" ? featureText("Wartet auf menschliche Prüfung", "Waiting for human review") : video.processingStatus == "held" ? featureText("Von der Moderation zurückgehalten", "Held by moderation") : NSLocalizedString("upload_state_\(video.processingStatus)", comment: "Upload status"))
                    if video.processingStatus == "no_vehicle" {
                        Button { Task { await recheck() } } label: {
                            Text(featureText("Nochmal prüfen", "Check again")).font(.headline).foregroundColor(AppColor.onBrand)
                                .padding(.horizontal, RVSpacing.xl).padding(.vertical, RVSpacing.m)
                                .background(AppColor.pulse, in: Capsule())
                        }
                        .disabled(rechecking)
                        if let recheckError { Text(recheckError).font(.footnote) }
                    }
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

    /// Zweite KI-Prüfung nach „kein Fahrzeug erkannt“ (der Server erlaubt genau eine je Video).
    private func recheck() async {
        rechecking = true; recheckError = nil
        defer { rechecking = false }
        do {
            _ = try await Functions.functions(region: "europe-west3").httpsCallable("requestVideoRecheck").call(["shortId": video.id])
            video.processingStatus = "processing"
        } catch { recheckError = error.localizedDescription }
    }
}
