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
                ForEach(sounds) { sound in
                    VStack(alignment:.leading,spacing:RVSpacing.s) {
                        Text(sound.title).font(.headline)
                        Link("Wikimedia Commons · CC0",destination:URL(string:sound.sourceUrl)!)
                        HStack {
                            Button(featureText("Anhören", "Preview")) { if let url=URL(string:sound.previewUrl) { preview.replaceCurrentItem(with:AVPlayerItem(url:url));preview.play() } }
                            Button(featureText("Verwenden", "Use")) { Task { await select(sound) } }.disabled(busy)
                        }
                    }
                }
            }.navigationTitle(featureText("Soundbibliothek", "Sound library"))
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }.task { await search() }.onDisappear { preview.pause() }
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
            let local=FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-sound-\(UUID().uuidString).mp3")
            try FileManager.default.moveItem(at:temporary,to:local)
            onSelect(local,sound.title);dismiss()
        }catch{message=error.localizedDescription}
    }
}
