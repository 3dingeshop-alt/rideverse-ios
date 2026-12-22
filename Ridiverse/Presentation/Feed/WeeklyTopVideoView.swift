import SwiftUI
import AVKit
import Photos
import UIKit

/// „Video erstellen“ für den eigenen Platz in „Top der Woche“: wird vollständig auf dem iPhone gerendert (9:16, 7 s,
/// ohne Ton – den wählt man in TikTok) und lässt sich teilen oder in Fotos speichern.
struct WeeklyTopVideoView: View {
    let user: User
    let rank: Int
    let video: ShortVideo

    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var player = AVPlayer()
    @State private var failed = false
    @State private var sharing = false
    @State private var saved = false
    @State private var message: String?
    @State private var loopObserver: NSObjectProtocol?

    var body: some View {
        NavigationStack {
            VStack(spacing: RVSpacing.m) {
                Group {
                    if file != nil {
                        VideoPlayer(player: player)
                    } else if failed {
                        ErrorStateView(message: featureText("Das Video konnte nicht erstellt werden.", "Could not create the video.")) { Task { await create() } }
                    } else {
                        VStack(spacing: RVSpacing.m) {
                            ProgressView().tint(AppColor.accent).scaleEffect(1.3)
                            Text(featureText("Dein Video wird gerendert …", "Rendering your video …"))
                                .font(.subheadline).foregroundColor(AppColor.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                if file != nil {
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Teilen", "Share")), isEnabled: true) { player.pause(); sharing = true }
                    RidiverseSecondaryButton(title: LocalizedStringKey(saved ? featureText("In Fotos gespeichert", "Saved to Photos")
                                                                             : featureText("In Fotos speichern", "Save to Photos"))) {
                        Task { await save() }
                    }
                }
            }
            .padding(RVSpacing.l)
            .background(RVBackdrop())
            .navigationTitle(featureText("Dein Wochen-Video", "Your weekly video"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }
        .rideverseAppearance()
        .task { await create() }
        .onDisappear {
            player.pause()
            if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
            loopObserver = nil
        }
        .sheet(isPresented: $sharing, onDismiss: { player.play() }) {
            if let file { RVShareSheet(items: [file]) }
        }
        .alert(featureText("Video speichern", "Save video"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    /// Bilder vorab laden: `ImageRenderer` wartet nicht auf `AsyncImage`.
    private static func image(_ address: String?) async -> UIImage? {
        guard let address, let url = URL(string: address),
              let result = try? await URLSession.shared.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UIImage(data: result.0)
    }

    @MainActor private func create() async {
        guard file == nil else { return }
        failed = false
        let avatar = await Self.image(user.avatarUrl)
        let cover = await Self.image(video.thumbnailUrl)
        let name = user.displayName.isEmpty ? user.username : user.displayName
        let username = user.username
        let place = rank, likes = video.likeCount, views = video.viewCount
        do {
            let url = try await PhoneVideoRenderer.render(sound: nil, seconds: 7, animated: 7) { time in
                let renderer = ImageRenderer(content: WeeklyTopCard(time: time, rank: place, name: name, username: username,
                                                                    likes: likes, views: views, avatar: avatar, cover: cover))
                renderer.scale = 3
                return renderer.cgImage
            }
            try Task.checkCancellation()
            file = url
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            loopObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in
                player.seek(to: .zero)
                player.play()
            }
            player.play()
        } catch { failed = true }
    }

    @MainActor private func save() async {
        guard let file, !saved else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = featureText("Bitte erlaube in den Einstellungen das Speichern in Fotos.", "Please allow saving to Photos in Settings.")
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
            }
            saved = true
            RVHaptic.success()
        } catch {
            message = featureText("Das Video konnte nicht gespeichert werden.", "The video could not be saved.")
        }
    }
}
