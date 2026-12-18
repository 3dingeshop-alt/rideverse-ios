import SwiftUI
import AVKit

struct VideoSoundPicker: View {
    /// url, title, soundSourceVideoId, soundSourceUid, soundSourceUsername
    let onSelect: (URL, String, String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sounds: [VideoSound] = []
    @State private var busy = false
    @State private var extractingId: String?
    @State private var message: String?
    @State private var preview = AVPlayer()
    @State private var playingId: String?
    private let repository = VideoSoundsRepository()
    var body: some View {
        NavigationStack {
            List {
                Text(featureText("Töne aus bestehenden Videos – wie beim Hochladen freigegeben. Der Sound wird beim Speichern in dein Video gemischt.", "Sounds from existing videos, as released by their creator. The sound is mixed into your video when saving.")).font(.footnote)
                if busy { ProgressView() }
                if let message { Text(message) }
                ForEach(sounds) { sound in row(sound) }
            }.navigationTitle(featureText("Sounds von Videos", "Sounds from videos"))
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }.task { await load() }.onDisappear { preview.pause() }
    }
    /// Jeder Knopf hat seinen eigenen Stil; sonst löst ein Tipp in der Zeile alle Knöpfe aus.
    private func row(_ sound: VideoSound) -> some View {
        HStack(spacing: RVSpacing.m) {
            Button { togglePreview(sound) } label: {
                Image(systemName: playingId == sound.id ? "pause.fill" : "play.fill")
                    .foregroundColor(playingId == sound.id ? AppColor.onBrand : AppColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(playingId == sound.id ? AppColor.pulse : AppColor.surfaceRaised, in: Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(featureText("Anhören", "Preview"))
            VStack(alignment: .leading, spacing: 2) {
                Text(sound.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !sound.creator.isEmpty {
                    Text("@\(sound.creator)").font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
            Spacer(minLength: RVSpacing.s)
            if extractingId == sound.id {
                ProgressView().frame(width: 60)
            } else {
                Button { Task { await select(sound) } } label: {
                    Text(featureText("Verwenden", "Use")).font(.footnote.weight(.bold)).foregroundColor(AppColor.onBrand)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                        .background(AppColor.pulse, in: Capsule())
                }
                .buttonStyle(.borderless)
                .disabled(extractingId != nil)
            }
        }
    }
    private func togglePreview(_ sound: VideoSound) {
        if playingId == sound.id { preview.pause(); playingId = nil; return }
        guard let url = URL(string: sound.videoUrl) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        preview.replaceCurrentItem(with: AVPlayerItem(url: url))
        preview.play()
        playingId = sound.id
    }
    private func load() async {
        guard !busy else { return }; busy = true; defer { busy = false }; message = nil
        do {
            let catalog = try await repository.list(); sounds = catalog.sounds
            if !catalog.available { message = featureText("Sounds derzeit nicht verfügbar.", "Sounds are currently unavailable.") }
            else if sounds.isEmpty { message = featureText("Noch keine Videos mit freigegebenem Ton vorhanden.", "No videos with a shareable sound yet.") }
        }
        catch { message = error.localizedDescription }
    }
    private func select(_ sound: VideoSound) async {
        guard extractingId == nil else { return }
        extractingId = sound.id; defer { extractingId = nil }
        preview.pause(); playingId = nil
        do {
            let local = try await VideoSoundExtractor.soundFile(videoUrl: sound.videoUrl)
            onSelect(local, sound.title, sound.id, sound.creatorUid, sound.creator)
            dismiss()
        } catch { message = featureText("Der Sound konnte nicht übernommen werden.", "This sound could not be used.") }
    }
}
