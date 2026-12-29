import SwiftUI
import AVKit

/// Sound-Auswahl im Stil von TikTok (21.12.2026): Tabs Beliebt / Für dich / Favoriten / Neueste, Suche mit Verlauf und
/// Vorschlägen, Liste mit Cover, Titel, „Autor · N Beiträge · Dauer“, Vorschau, Favorit und Haken zum Übernehmen.
/// Die Sounds liefert der Server (`getReusableSounds`: Originaltöne freigegebener Videos); Sortierung und Suche laufen auf dem Gerät.
struct VideoSoundPicker: View {
    /// url, title, soundSourceVideoId, soundSourceUid, soundSourceUsername
    let onSelect: (URL, String, String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = SoundPickerStore()
    @State private var sounds: [VideoSound] = []
    @State private var found: [VideoSound] = []
    /// Der Server hat nicht geantwortet; gezeigt werden nur Treffer aus der geladenen Liste.
    @State private var searchOffline = false
    @State private var searchBusy = false
    @State private var tab = Tab.newest
    @State private var query = ""
    @State private var searching = false
    @State private var submitted = ""
    @State private var showAllHistory = false
    @State private var busy = false
    @State private var extractingId: String?
    @State private var message: String?
    @State private var preview = AVPlayer()
    @State private var playingId: String?
    @FocusState private var focused: Bool
    private let repository = VideoSoundsRepository()

    private enum Tab: CaseIterable {
        case newest, popular, forYou, favorites
        var title: String {
            switch self {
            case .popular: return featureText("Beliebt", "Popular")
            case .forYou: return featureText("Für dich", "For you")
            case .favorites: return featureText("Favoriten", "Favorites")
            case .newest: return featureText("Neueste", "Newest")
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                if searching && submitted.isEmpty { suggestions } else if !submitted.isEmpty { results } else { tabs; list(for: tab) }
            }
            .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Sounds", "Sounds")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        }
        .task { await load() }
        .onDisappear { preview.pause() }
    }

    // MARK: Suche

    private var searchField: some View {
        HStack(spacing: RVSpacing.s) {
            HStack(spacing: RVSpacing.s) {
                Image(systemName: "magnifyingglass").foregroundColor(AppColor.textSecondary)
                TextField(featureText("Sounds suchen", "Search sounds"), text: $query)
                    .focused($focused).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit { submit(query) }
                    .onChange(of: focused) { on in if on { searching = true } }
                    .onChange(of: query) { value in if value.isEmpty { submitted = "" } }
                if !query.isEmpty {
                    Button { query = ""; submitted = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary) }
                        .accessibilityLabel(featureText("Leeren", "Clear"))
                }
            }
            .padding(.horizontal, RVSpacing.m).frame(minHeight: 40)
            .background(AppColor.surfaceRaised, in: Capsule())
            if searching {
                Button(featureText("Abbrechen", "Cancel")) { query = ""; submitted = ""; searching = false; focused = false }
                    .font(.subheadline)
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
    }

    private func submit(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        query = value; submitted = value; store.remember(value); focused = false
        Task { await search(value) }
    }

    /// Die Suche läuft auf dem Server über die Titel aller freigegebenen Videos, nicht nur über die geladene Liste.
    private func search(_ value: String) async {
        searchBusy = true; found = []
        let result = try? await repository.list(query: value)
        guard submitted == value else { return }
        searchBusy = false
        searchOffline = result == nil
        found = result?.sounds ?? sounds.filter { "\($0.title) \($0.creator)".lowercased().contains(value.lowercased()) }
    }

    private var suggestions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !store.history.isEmpty {
                    ForEach(showAllHistory ? store.history : Array(store.history.prefix(4)), id: \.self) { entry in
                        HStack {
                            Button { submit(entry) } label: {
                                Label(entry, systemImage: "clock").foregroundColor(AppColor.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button { store.forget(entry) } label: { Image(systemName: "xmark").foregroundColor(AppColor.textSecondary).padding(RVSpacing.s) }
                                .accessibilityLabel(featureText("Aus Verlauf löschen", "Remove from history"))
                        }
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                    }
                    if store.history.count > 4 && !showAllHistory {
                        Button { showAllHistory = true } label: {
                            Label(featureText("Mehr anzeigen", "Show more"), systemImage: "chevron.down").font(.footnote).foregroundColor(AppColor.textSecondary)
                        }.padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                    }
                }
                RVSectionHeader(title: featureText("Vielleicht gefällt dir", "You might like"))
                ForEach(Array(sounds.sorted { $0.useCount > $1.useCount }.prefix(6))) { sound in
                    Button { submit(sound.title) } label: {
                        Label(sound.title, systemImage: "magnifyingglass").lineLimit(1).foregroundColor(AppColor.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                }
            }
        }
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if searchOffline && !searchBusy {
                    VStack(alignment: .leading, spacing: RVSpacing.xs) {
                        Text(featureText("Die Suche ist gerade nicht erreichbar. Du siehst nur Treffer aus der geladenen Liste.", "Search cannot be reached right now. You only see matches from the loaded list."))
                            .font(.footnote).foregroundColor(AppColor.warning)
                        Button(featureText("Erneut versuchen", "Try again")) { Task { await search(submitted) } }.font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
                    }
                    .padding(RVSpacing.l)
                }
                if searchBusy {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if found.isEmpty {
                    Text(featureText("Keine passenden Sounds.", "No matching sounds.")).font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
                } else {
                    RVSectionHeader(title: featureText("Videos mit ähnlichen Sounds", "Videos with similar sounds"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: RVSpacing.m) { ForEach(found.prefix(10)) { similar($0) } }.padding(.horizontal, RVSpacing.l)
                    }
                    ForEach(found) { row($0) }
                }
            }
        }
    }

    private func similar(_ sound: VideoSound) -> some View {
        Button { togglePreview(sound) } label: {
            VStack(alignment: .leading, spacing: 4) {
                cover(sound, size: 96)
                Text(sound.title).font(.caption).lineLimit(1).frame(width: 96, alignment: .leading)
            }
        }.buttonStyle(.plain)
    }

    // MARK: Tabs und Liste

    private var tabs: some View {
        HStack(spacing: RVSpacing.s) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Text(item.title).font(.subheadline.weight(tab == item ? .bold : .regular))
                        .foregroundColor(tab == item ? AppColor.onBrand : AppColor.textPrimary)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.xs + 2)
                        .background(tab == item ? AppColor.pulse : AppColor.surfaceRaised, in: Capsule())
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l).padding(.bottom, RVSpacing.s)
    }

    private func ordered(_ tab: Tab) -> [VideoSound] {
        switch tab {
        case .popular: return sounds.sorted { ($0.useCount, $0.likeCount) > ($1.useCount, $1.likeCount) }
        case .newest: return sounds.sorted { $0.createdAt > $1.createdAt }
        case .favorites: return sounds.filter { store.favorites.contains($0.id) }
        case .forYou:
            // Ohne Verlaufsdaten: Mischung aus Beliebtheit und Aktualität, je Gerät stabil.
            return sounds.sorted { score($0) > score($1) }
        }
    }

    private func score(_ sound: VideoSound) -> Double {
        let age = max(0, Date().timeIntervalSince1970 * 1000 - sound.createdAt) / 86_400_000
        return Double(sound.useCount) * 2 + Double(sound.likeCount) * 0.1 + max(0, 30 - age) * 0.3
    }

    private func list(for tab: Tab) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if busy { ProgressView().frame(maxWidth: .infinity).padding() }
                if let message { Text(message).font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l) }
                if tab == .favorites && store.favorites.isEmpty && !busy {
                    Text(featureText("Tippe bei einem Sound auf das Lesezeichen, um ihn hier zu merken.", "Tap the bookmark on a sound to keep it here."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
                }
                ForEach(ordered(tab)) { row($0) }
                Text(featureText("Töne aus bestehenden Videos – wie beim Hochladen freigegeben. Der Sound wird beim Speichern in dein Video gemischt.",
                                 "Sounds from existing videos, as released by their creator. The sound is mixed into your video when saving."))
                    .font(.caption).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
            }
        }
    }

    private func cover(_ sound: VideoSound, size: CGFloat) -> some View {
        ZStack {
            AppColor.surfaceRaised
            AppColor.brandGradient.opacity(0.28)
            if let urlText = sound.thumbnailUrl, let url = URL(string: urlText) {
                CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in if let image = phase.image { image.resizable().scaledToFill() } }
            }
            Image(systemName: playingId == sound.id ? "pause.fill" : "play.fill").foregroundColor(AppColor.onMedia).shadow(radius: 2)
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        .contentShape(Rectangle())
    }

    private func detail(_ sound: VideoSound) -> String {
        var parts: [String] = []
        if !sound.creator.isEmpty { parts.append(sound.creator) }
        parts.append(featureText("\(sound.useCount) Beiträge", "\(sound.useCount) videos"))
        if sound.duration > 0 { parts.append(String(format: "0:%02d", min(59, Int(sound.duration.rounded())))) }
        return parts.joined(separator: " · ")
    }

    /// Jeder Knopf hat seinen eigenen Stil; sonst löst ein Tipp in der Zeile alle Knöpfe aus.
    private func row(_ sound: VideoSound) -> some View {
        let active = playingId == sound.id
        return HStack(spacing: RVSpacing.m) {
            Button { togglePreview(sound) } label: { cover(sound, size: 56) }.buttonStyle(.borderless)
                .accessibilityLabel(featureText("Anhören", "Preview"))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if active { Image(systemName: "waveform").font(.caption).foregroundColor(AppColor.pulse) }
                    Text(sound.title).font(.subheadline.weight(.semibold)).foregroundColor(active ? AppColor.pulse : AppColor.textPrimary).lineLimit(1)
                }
                Text(detail(sound)).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: RVSpacing.s)
            Button { store.toggleFavorite(sound.id) } label: {
                Image(systemName: store.favorites.contains(sound.id) ? "bookmark.fill" : "bookmark")
                    .foregroundColor(store.favorites.contains(sound.id) ? AppColor.pulse : AppColor.textSecondary).frame(width: 36, height: 44)
            }
            .buttonStyle(.borderless).accessibilityLabel(featureText("Favorit", "Favorite"))
            if extractingId == sound.id {
                ProgressView().frame(width: 44)
            } else {
                Button { Task { await select(sound) } } label: {
                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundColor(AppColor.onBrand)
                        .frame(width: 36, height: 36).background(AppColor.pulse, in: Circle())
                }
                .buttonStyle(.borderless).disabled(extractingId != nil)
                .accessibilityLabel(featureText("Verwenden", "Use"))
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xs + 2)
    }

    // MARK: Aktionen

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
            guard try await FeedRepository().canReuseSound(of: sound.id) else {
                sounds.removeAll { $0.id == sound.id }
                message = SoundNotAllowedError().localizedDescription
                return
            }
            let local = try await VideoSoundExtractor.soundFile(videoUrl: sound.videoUrl)
            onSelect(local, sound.title, sound.id, sound.creatorUid, sound.creator)
            dismiss()
        } catch { message = featureText("Der Sound konnte nicht übernommen werden.", "This sound could not be used.") }
    }
}
