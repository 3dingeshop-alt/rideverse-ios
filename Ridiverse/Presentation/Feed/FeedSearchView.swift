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
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.featureString("title")).foregroundColor(AppColor.textPrimary)
                            Text("@\(row.featureString("username")) · \(row.featureString("collection"))").font(.caption).foregroundColor(AppColor.textSecondary)
                        }
                    }.disabled(busy)
                }
                if query.trimmingCharacters(in: .whitespaces).count >= 2 && rows.isEmpty && !busy && message == nil { Text(featureText("Keine Treffer.", "No results.")) }
            }.searchable(text:$query,prompt:featureText("Titel, Text, Hashtag oder Nutzername", "Title, text, hashtag or username"))
                .navigationTitle(featureText("Community durchsuchen", "Search the community"))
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
