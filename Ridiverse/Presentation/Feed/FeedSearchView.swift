import SwiftUI
import FirebaseFirestore

/// Suche als durchscheinendes Glas-Sheet mit schlankem Suchfeld (keine große schwarze Fläche).
/// Android: `FeedSearchSheet`.
struct FeedSearchView: View {
    let onUser: (String) -> Void
    let onItem: (FeedItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var rows: [[String: Any]] = []
    @State private var busy = false
    @State private var message: String?
    private let api = SafetyViewModel()

    var body: some View {
        VStack(spacing: RVSpacing.m) {
            ZStack {
                Text(featureText("Suche", "Search")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                HStack {
                    Spacer()
                    Button(featureText("Schließen", "Close")) { dismiss() }
                        .font(.subheadline).foregroundColor(AppColor.accent)
                }
            }
            .padding(.top, RVSpacing.l)
            RVSearchField(placeholder: featureText("Titel, Text, Hashtag oder Nutzername", "Title, text, hashtag or username"), text: $query)
            if busy { ProgressView().tint(AppColor.accent) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows, id: \.searchIdentity) { row in
                        Button {
                            if row.featureString("collection") == "users" { onUser(row.featureString("id")); dismiss() }
                            else { Task { await open(row) } }
                        } label: { resultRow(row) }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, 48)
                    }
                    if query.trimmingCharacters(in: .whitespaces).count >= 2 && rows.isEmpty && !busy && message == nil {
                        Text(featureText("Keine Treffer.", "No results.")).font(.subheadline).foregroundColor(AppColor.textSecondary).padding(.top, RVSpacing.l)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, RVSpacing.l)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // Durchscheinend wie früher: Sheet-Hintergrund klar, nur ein zarter Glasschleier über dem Feed.
        .background(.ultraThinMaterial.opacity(0.55))
        .modifier(ClearSheetBackground())
        .rideverseAppearance()
        .task(id: query) {
            guard query.trimmingCharacters(in: .whitespaces).count >= 2 else { rows = []; return }
            do {
                try await Task.sleep(nanoseconds: 400_000_000); try Task.checkCancellation(); busy = true; defer { busy = false }
                let response = try await api.call("searchCommunityFeed", ["query": String(query.prefix(80))]); try Task.checkCancellation()
                rows = response.featureRows("results")
            } catch is CancellationError {} catch { message = featureText(error.localizedDescription, "Search is unavailable. The new server version and search index are required.") }
        }
        .toast($message, isError: true)
    }

    private func resultRow(_ row: [String: Any]) -> some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: resultSymbol(row.featureString("collection")))
                .font(.system(size: 15, weight: .semibold)).foregroundColor(AppColor.accent)
                .frame(width: 36, height: 36).background(AppColor.fieldGlass, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(row.featureString("title")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
                Text("@\(row.featureString("username")) · \(resultKind(row.featureString("collection")))").font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, RVSpacing.s)
        .contentShape(Rectangle())
    }
    private func resultSymbol(_ collection: String) -> String { collection == "users" ? "person.fill" : collection == "shorts" ? "play.fill" : "text.bubble.fill" }
    private func resultKind(_ collection: String) -> String { collection == "users" ? featureText("Fahrer", "Rider") : collection == "shorts" ? "Video" : featureText("Beitrag", "Post") }
    private func open(_ row: [String: Any]) async {
        busy = true; defer { busy = false }
        do {
            let collection = row.featureString("collection")
            guard ["shorts", "posts"].contains(collection) else { return }
            let doc = try await Firestore.firestore().collection(collection).document(row.featureString("id")).getDocument()
            guard let data = doc.data(), data["isHiddenByModerator"] as? Bool != true else { return }
            let item: FeedItem = collection == "shorts" ? .video(ShortVideo(id: doc.documentID, data: data)) : .post(Post(id: doc.documentID, data: data))
            onItem(item); dismiss()
        } catch { message = error.localizedDescription }
    }
}
private struct ClearSheetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) { content.presentationBackground(.clear).presentationCornerRadius(RVRadius.xl) } else { content }
    }
}
private extension Dictionary where Key == String, Value == Any { var searchIdentity: String { featureString("collection") + ":" + featureString("id") } }
