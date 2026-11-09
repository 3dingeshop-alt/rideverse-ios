import SwiftUI
import FirebaseFirestore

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
        NavigationStack {
            List {
                if busy { ProgressView() }
                ForEach(rows, id: \.searchIdentity) { row in
                    Button {
                        if row.featureString("collection") == "users" { onUser(row.featureString("id")); dismiss() }
                        else { Task { await open(row) } }
                    } label: {
                        HStack(spacing: RVSpacing.m) {
                            Image(systemName: resultSymbol(row.featureString("collection")))
                                .font(.system(size: 15, weight: .semibold)).foregroundColor(AppColor.accent)
                                .frame(width: 36, height: 36).background(AppColor.surfaceElevated, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.featureString("title")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
                                Text("@\(row.featureString("username")) · \(resultKind(row.featureString("collection")))").font(.caption).foregroundColor(AppColor.textSecondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }.disabled(busy)
                    .listRowBackground(AppColor.background)
                    .listRowSeparatorTint(AppColor.separator)
                }
                if query.trimmingCharacters(in: .whitespaces).count >= 2 && rows.isEmpty && !busy && message == nil { Text(featureText("Keine Treffer.", "No results.")) }
            }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(AppColor.background)
                .searchable(text:$query,placement:.navigationBarDrawer(displayMode:.always),prompt:featureText("Titel, Text, Hashtag oder Nutzername", "Title, text, hashtag or username"))
                .navigationTitle(featureText("Suche", "Search"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.navigationBarTrailing) { Button(featureText("Schließen", "Close")) { dismiss() } } }
                .task(id:query) {
                    guard query.trimmingCharacters(in:.whitespaces).count >= 2 else { rows=[];return }
                    do {
                        try await Task.sleep(nanoseconds:400_000_000);try Task.checkCancellation();busy=true;defer{busy=false}
                        let response=try await api.call("searchCommunityFeed",["query":String(query.prefix(80))]);try Task.checkCancellation()
                        rows=response.featureRows("results")
                    } catch is CancellationError {} catch { message=featureText(error.localizedDescription,"Search is unavailable. The new server version and search index are required.") }
                }.toast($message,isError:true)
        }
    }
    private func resultSymbol(_ collection:String)->String { collection=="users" ? "person.fill" : collection=="shorts" ? "play.fill" : "text.bubble.fill" }
    private func resultKind(_ collection:String)->String { collection=="users" ? featureText("Fahrer","Rider") : collection=="shorts" ? "Video" : featureText("Beitrag","Post") }
    private func open(_ row:[String:Any]) async {
        busy=true;defer{busy=false}
        do {
            let collection=row.featureString("collection")
            guard ["shorts","posts"].contains(collection) else { return }
            let doc=try await Firestore.firestore().collection(collection).document(row.featureString("id")).getDocument()
            guard let data=doc.data(),data["isHiddenByModerator"] as? Bool != true else { return }
            let item:FeedItem=collection=="shorts" ? .video(ShortVideo(id:doc.documentID,data:data)) : .post(Post(id:doc.documentID,data:data))
            onItem(item);dismiss()
        } catch { message=error.localizedDescription }
    }
}
private extension Dictionary where Key == String,Value == Any { var searchIdentity:String { featureString("collection")+":"+featureString("id") } }
