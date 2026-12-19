import SwiftUI
import FirebaseFirestore

/// Suche wie bei TikTok: Verlauf und Vorschläge, danach Reiter „Top / Videos / Nutzer“ mit zweispaltigem Raster.
/// Android folgt mit dem nächsten Android-Umbau.
struct FeedSearchView: View {
    var suggestions: [String] = []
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
            if showsResults { results } else { start }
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
                    if !history.entries.isEmpty { RVDivider().padding(.vertical, RVSpacing.s) }
                    Text(featureText("Vielleicht gefällt dir", "You may like")).font(.subheadline.weight(.bold)).padding(.vertical, RVSpacing.s)
                    ForEach(suggestions, id: \.self) { word in
                        Button { search(word) } label: {
                            HStack(spacing: RVSpacing.m) {
                                Circle().fill(AppColor.accent).frame(width: 6, height: 6)
                                Text(word).lineLimit(1)
                                Spacer(minLength: 0)
                            }.padding(.vertical, RVSpacing.s).contentShape(Rectangle())
                        }
                    }
                }
            }
            .font(.subheadline)
            .buttonStyle(.plain)
            .padding(.horizontal, RVSpacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(SearchTab.allCases) { value in
                    Button { tab = value } label: {
                        VStack(spacing: RVSpacing.xs) {
                            Text(value.title).font(.subheadline.weight(tab == value ? .bold : .regular))
                                .foregroundColor(tab == value ? AppColor.textPrimary : AppColor.textSecondary)
                            Rectangle().fill(tab == value ? AppColor.accent : .clear).frame(height: 2)
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            RVDivider()
            ScrollView {
                let users = rows.filter { $0.collection == "users" }
                let content = rows.filter { $0.collection != "users" && (tab != .videos || $0.collection == "shorts") }
                LazyVStack(spacing: 0) {
                    if busy { ProgressView().tint(AppColor.accent).padding(RVSpacing.xl) }
                    if tab != .videos {
                        ForEach(tab == .top ? Array(users.prefix(3)) : users) { hit in
                            Button { onUser(hit.sourceId); dismiss() } label: { SearchUserRow(hit: hit) }.buttonStyle(.plain)
                        }
                    }
                    if tab != .users {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: RVSpacing.xs, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: RVSpacing.m) {
                            ForEach(content) { hit in
                                Button { Task { await open(hit) } } label: { SearchGridCell(hit: hit) }
                                    .buttonStyle(.plain).disabled(busy)
                            }
                        }
                        .padding(RVSpacing.xs)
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
        query = value; submitted = value; focused = false; rows = []; tab = .top
        history.add(value)
        busy = true
        Task {
            defer { if submitted == value { busy = false } }
            do {
                let response = try await api.call("searchCommunityFeed", ["query": value])
                if submitted == value { rows = response.featureRows("results").map(SearchHit.init) }
            } catch {
                if submitted == value { message = error.localizedDescription }
            }
        }
    }

    private func open(_ hit: SearchHit) async {
        busy = true; defer { busy = false }
        do {
            guard ["shorts", "posts"].contains(hit.collection) else { return }
            let doc = try await Firestore.firestore().collection(hit.collection).document(hit.sourceId).getDocument()
            guard let data = doc.data(), data["isHiddenByModerator"] as? Bool != true else { return }
            let item: FeedItem = hit.collection == "shorts" ? .video(ShortVideo(id: doc.documentID, data: data)) : .post(Post(id: doc.documentID, data: data))
            onItem(item); dismiss()
        } catch { message = error.localizedDescription }
    }
}
