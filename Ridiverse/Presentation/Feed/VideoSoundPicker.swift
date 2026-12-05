import SwiftUI
import AVKit

struct VideoSoundPicker: View {
    let onSelect: (URL,String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = "music"
    @State private var sounds: [VideoSound] = []
    @State private var busy = false
    @State private var message: String?
    @State private var preview = AVPlayer()
    @State private var playingId: String?
    private let repository = VideoSoundsRepository()
    var body: some View {
        NavigationStack {
            List {
                HStack {
                    TextField(featureText("Sound suchen", "Search sounds"),text:$query).onSubmit { Task { await search() } }
                    Button(featureText("Suchen", "Search")) { Task { await search() } }.disabled(busy || query.count<2)
                }
                Text(featureText("Kostenlos nutzbare CC0-Sounds von Wikimedia Commons. Der Sound wird beim Speichern in dein Video gemischt.", "Free-to-use CC0 sounds from Wikimedia Commons. The sound is mixed into your video when saving.")).font(.footnote)
                if busy { ProgressView() }
                if let message { Text(message) }
                ForEach(sounds) { sound in row(sound) }
            }.navigationTitle(featureText("Soundbibliothek", "Sound library"))
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }.task { await search() }.onDisappear { preview.pause() }
    }
    /// Jeder Knopf hat seinen eigenen Stil; sonst löst ein Tipp in der Zeile alle Knöpfe (auch den Link zur Webseite) aus.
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
                Text((sound.title as NSString).deletingPathExtension).font(.subheadline.weight(.semibold)).lineLimit(2)
                HStack(spacing: RVSpacing.xs) {
                    Text("CC0").font(.caption).foregroundColor(AppColor.textSecondary)
                    if let source = URL(string: sound.sourceUrl) {
                        Link(destination: source) { Image(systemName: "info.circle").font(.caption) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(featureText("Quelle", "Source"))
                    }
                }
            }
            Spacer(minLength: RVSpacing.s)
            Button { Task { await select(sound) } } label: {
                Text(featureText("Verwenden", "Use")).font(.footnote.weight(.bold)).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                    .background(AppColor.pulse, in: Capsule())
            }
            .buttonStyle(.borderless)
            .disabled(busy)
        }
    }
    private func togglePreview(_ sound: VideoSound) {
        if playingId == sound.id { preview.pause(); playingId = nil; return }
        guard let url = URL(string: sound.previewUrl) else { return }
        preview.replaceCurrentItem(with: AVPlayerItem(url: url))
        preview.play()
        playingId = sound.id
    }
    private func search() async {
        guard !busy else { return };busy=true;defer {busy=false};message=nil
        do { let catalog=try await repository.search(query:query);sounds=catalog.sounds;if !catalog.available {message=featureText("Soundbibliothek derzeit nicht verfügbar.", "Sound library is currently unavailable.")} else if sounds.isEmpty {message=featureText("Keine passenden CC0-Sounds gefunden. Probiere einen anderen Suchbegriff.", "No matching CC0 sounds found. Try another search term.")} }
        catch { message=error.localizedDescription }
    }
    private func select(_ sound:VideoSound) async {
        busy=true;defer{busy=false};preview.pause()
        do {
            guard let url=URL(string:sound.previewUrl),url.scheme=="https",url.host=="upload.wikimedia.org" else {throw URLError(.badURL)}
            let (temporary,response)=try await URLSession.shared.download(from:url)
            guard response.url?.host=="upload.wikimedia.org",let http=response as? HTTPURLResponse,http.statusCode==200,
                  let size=(try? FileManager.default.attributesOfItem(atPath:temporary.path)[.size]) as? NSNumber,size.intValue<=15*1024*1024 else {throw URLError(.dataLengthExceedsMaximum)}
            // Dateiendung passend zum Format (MP3 oder WAV), sonst lässt sich der Ton später nicht mischen.
            let local=FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-sound-\(UUID().uuidString).\(url.pathExtension.lowercased() == "wav" ? "wav" : "mp3")")
            try FileManager.default.moveItem(at:temporary,to:local)
            onSelect(local,sound.title);dismiss()
        }catch{message=error.localizedDescription}
    }
}
