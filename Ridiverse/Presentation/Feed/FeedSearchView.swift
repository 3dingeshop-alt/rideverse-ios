import SwiftUI
import FirebaseFirestore

/// Suche wie bei TikTok: Verlauf und Vorschläge, danach Reiter „Top / Videos / Nutzer“ mit zweispaltigem Raster.
/// Android folgt mit dem nächsten Android-Umbau.
struct FeedSearchView: View {
    var suggestions: [String] = []
    /// Sichtbare, schon geladene Inhalte: liefern Treffer sofort beim Tippen, der Server ergänzt den Rest.
    var loaded: [FeedItem] = []
    let onUser: (String) -> Void
    let onItem: (FeedItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var history = SearchHistory()
    @State private var query = ""
    @State private var submitted = ""
    @State private var rows: [SearchHit] = []
    @State private var tab = SearchTab.top
    @State private var busy = false
    @State private var showAllHistory = false
    @State private var message: String?
    @State private var opening: String?
    @Namespace private var tabs
    @FocusState private var focused: Bool
    private let api = SafetyViewModel()

    private enum SearchTab: CaseIterable, Identifiable {
        case top, videos, users
        var id: Self { self }
        var title: String {
            switch self {
            case .top: return "Top"
            case .videos: return "Videos"
            case .users: return featureText("Nutzer", "Users")
            }
        }
    }

    /// Ergebnisse gelten nur, solange der Suchbegriff im Feld unverändert ist.
    private var showsResults: Bool { !submitted.isEmpty && submitted == query }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if showsResults {
                results.transition(.opacity)
            } else if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                instant
            } else {
                start.transition(.opacity)
            }
        }
        .background(AppColor.background.ignoresSafeArea())
        .foregroundColor(AppColor.textPrimary)
        .rideverseAppearance()
        .onAppear { focused = true }
        .toast($message, isError: true)
    }

    private var bar: some View {
        HStack(spacing: RVSpacing.s) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.headline).frame(width: 32, height: 36).contentShape(Rectangle())
            }
            .accessibilityLabel(featureText("Zurück", "Back"))
            HStack(spacing: RVSpacing.s) {
                Image(systemName: "magnifyingglass").foregroundColor(AppColor.textSecondary)
                TextField(featureText("Suchen", "Search"), text: $query)
                    .focused($focused).submitLabel(.search).autocorrectionDisabled()
                    .onSubmit { search(query) }
                if !query.isEmpty {
                    Button { query = ""; submitted = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary)
                    }.accessibilityLabel(featureText("Eingabe löschen", "Clear"))
                }
            }
            .font(.subheadline)
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .background(AppColor.surfaceElevated, in: Capsule())
            Button(featureText("Suchen", "Search")) { search(query) }
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                .disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
    }

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(showAllHistory ? history.entries : Array(history.entries.prefix(6)), id: \.self) { entry in
                    HStack(spacing: RVSpacing.m) {
                        Button { search(entry) } label: {
                            HStack(spacing: RVSpacing.m) {
                                Image(systemName: "clock").foregroundColor(AppColor.textSecondary)
                                Text(entry).lineLimit(2)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        Button { history.remove(entry) } label: {
                            Image(systemName: "xmark").font(.caption).foregroundColor(AppColor.textSecondary)
                                .frame(width: 32, height: 32).contentShape(Rectangle())
                        }.accessibilityLabel(featureText("Aus dem Verlauf entfernen", "Remove from history"))
                    }
                    .padding(.vertical, RVSpacing.xs)
                }
                if history.entries.count > 6 {
                    Button(showAllHistory ? featureText("Weniger anzeigen", "Show less") : featureText("Mehr anzeigen", "Show more")) { showAllHistory.toggle() }
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, RVSpacing.s)
                }
                if !suggestions.isEmpty {
                    Text(featureText("Gerade beliebt", "Popular right now")).font(RVType.section).padding(.top, RVSpacing.l).padding(.bottom, RVSpacing.s)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: RVSpacing.s)], alignment: .leading, spacing: RVSpacing.s) {
                        ForEach(suggestions, id: \.self) { word in
                            Button { search(word) } label: {
                                Text(word).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity).padding(.horizontal, RVSpacing.s).padding(.vertical, RVSpacing.m - 2)
                                    .background(AppColor.accentSoft, in: Capsule())
                            }.buttonStyle(RVPressStyle(scale: 0.94))
                        }
                    }
                }
                if !favorites.isEmpty {
                    Text(featureText("Kommt gut an", "Doing well")).font(RVType.section).padding(.top, RVSpacing.xl).padding(.bottom, RVSpacing.s)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s, alignment: .top), count: 3), spacing: RVSpacing.m) {
                        ForEach(favorites) { hit in
                            Button { Task { await open(hit) } } label: { SearchGridCell(hit: hit) }.buttonStyle(RVPressStyle())
                        }
                    }
                    .padding(.bottom, RVSpacing.xl)
                }
            }
            .font(.subheadline)
            .buttonStyle(.plain)
            .padding(.horizontal, RVSpacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var favorites: [SearchHit] {
        // Nur Inhalte der letzten sieben Tage.
        let oldest = Int64((Date().timeIntervalSince1970 - 7 * 86_400) * 1000)
        return loaded.filter { $0.isVideo && $0.likeCount > 0 && $0.createdAtEpochMillis >= oldest }.sorted { $0.likeCount > $1.likeCount }.prefix(6).map { SearchHit(item: $0) }
    }

    /// Während des Tippens: Treffer aus dem geladenen Feed, ganz unten die Suche in der ganzen Community.
    private var instant: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(SearchHit.local(query, in: loaded).prefix(8))) { hit in
                    Button {
                        if hit.collection == "users" { onUser(hit.sourceId); dismiss() } else { Task { await open(hit) } }
                    } label: {
                        if hit.collection == "users" { SearchUserRow(hit: hit) } else { contentRow(hit) }
                    }
                    .buttonStyle(RVPressStyle())
                }
                Button { search(query) } label: {
                    HStack(spacing: RVSpacing.m) {
                        Image(systemName: "magnifyingglass").frame(width: 48)
                        Text(featureText("Überall nach „\(query)“ suchen", "Search everywhere for “\(query)”")).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RVPressStyle())
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func contentRow(_ hit: SearchHit) -> some View {
        HStack(spacing: RVSpacing.m) {
            Color.clear.frame(width: 48, height: 48)
                .overlay {
                    if let url = hit.imageUrl {
                        CachedAsyncImage(url: url, maxPixels: RVImageCache.avatarPixels) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() } else { RVImagePlaceholder() }
                        }
                    } else {
                        ZStack { AppColor.surfaceElevated; Image(systemName: "text.bubble").foregroundColor(AppColor.textSecondary) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.title).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(hit.username).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .contentShape(Rectangle())
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(SearchTab.allCases) { value in
                    Button { withAnimation(RVMotion.settle) { tab = value } } label: {
                        VStack(spacing: RVSpacing.xs) {
                            Text(value.title).font(.subheadline.weight(tab == value ? .bold : .regular))
                                .foregroundColor(tab == value ? AppColor.textPrimary : AppColor.textSecondary)
                            ZStack {
                                Color.clear
                                if tab == value { Capsule().fill(AppColor.accent).matchedGeometryEffect(id: "searchTab", in: tabs) }
                            }.frame(height: 3)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            RVDivider()
            ScrollView {
                let users = rows.filter { $0.collection == "users" }
                let content = rows.filter { $0.collection != "users" && (tab != .videos || $0.collection == "shorts") }
                LazyVStack(spacing: 0) {
                    if busy { ProgressView().tint(AppColor.accent).padding(rows.isEmpty ? RVSpacing.xl : RVSpacing.s) }
                    if tab != .videos {
                        ForEach(tab == .top ? Array(users.prefix(3)) : users) { hit in
                            Button { onUser(hit.sourceId); dismiss() } label: { SearchUserRow(hit: hit) }.buttonStyle(RVPressStyle())
                        }
                    }
                    if tab != .users {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: RVSpacing.xs, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: RVSpacing.m) {
                            ForEach(content) { hit in
                                Button { Task { await open(hit) } } label: { SearchGridCell(hit: hit, opening: opening == hit.id) }
                                    .buttonStyle(RVPressStyle())
                            }
                        }
                        .padding(RVSpacing.s)
                    }
                    let empty = tab == .users ? users.isEmpty : tab == .videos ? content.isEmpty : rows.isEmpty
                    if empty && !busy {
                        Text(featureText("Keine Treffer.", "No results.")).font(.subheadline).foregroundColor(AppColor.textSecondary).padding(.top, RVSpacing.xl)
                    }
                }
            }
        }
    }

    private func search(_ raw: String) {
        let value = String(raw.trimmingCharacters(in: .whitespaces).prefix(80))
        guard value.count >= 2 else { return }
        query = value; submitted = value; focused = false; tab = .top
        // Bekanntes steht sofort da; die Antwort des Servers ersetzt es.
        rows = SearchHit.local(value, in: loaded)
        history.add(value)
        busy = true
        Task {
            defer { if submitted == value { busy = false } }
            do {
                let response = try await api.call("searchCommunityFeed", ["query": value])
                if submitted == value {
                    let found = response.featureRows("results").map { SearchHit($0) }
                    let ids = Set(found.map(\.id))
                    withAnimation(RVMotion.fade) { rows = found + rows.filter { !ids.contains($0.id) } }
                }
            } catch {
                if submitted == value { message = error.localizedDescription }
            }
        }
    }

    private func open(_ hit: SearchHit) async {
        if let item = loaded.first(where: { SearchHit(item: $0).id == hit.id }) { onItem(item); dismiss(); return }
        guard opening == nil else { return }
        opening = hit.id
        defer { opening = nil }
        do {
            guard ["shorts", "posts"].contains(hit.collection) else { return }
            let doc = try await Firestore.firestore().collection(hit.collection).document(hit.sourceId).getDocument()
            guard let data = doc.data(), data["isHiddenByModerator"] as? Bool != true else {
                message = featureText("Dieser Inhalt ist nicht mehr verfügbar.", "This content is no longer available.")
                return
            }
            let item: FeedItem = hit.collection == "shorts" ? .video(ShortVideo(id: doc.documentID, data: data)) : .post(Post(id: doc.documentID, data: data))
            onItem(item); dismiss()
        } catch { message = error.localizedDescription }
    }
}
