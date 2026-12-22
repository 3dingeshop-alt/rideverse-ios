import SwiftUI
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class ReportVisibility: ObservableObject {
    static let shared = ReportVisibility()
    @Published private var keys = Set<String>()
    private var ownerUid: String?
    private var listener: ListenerRegistration?

    func contains(_ key: String) -> Bool {
        ownerUid == Auth.auth().currentUser?.uid && keys.contains(key)
    }
    func mark(_ key: String) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        if ownerUid != uid { keys = []; ownerUid = uid; listener?.remove(); listener = nil }
        keys.insert(key)
    }
    /// Nimmt eine sofort angezeigte Meldung zurück, wenn der Server sie nicht angenommen hat.
    func unmark(_ key: String) { keys.remove(key) }
    func refresh() async {
        guard let uid = Auth.auth().currentUser?.uid else {
            listener?.remove(); listener = nil; ownerUid = nil; keys = []; return
        }
        if ownerUid != uid { listener?.remove(); listener = nil; ownerUid = uid; keys = [] }
        let query = Firestore.firestore().collection("contentReports").whereField("reporterUid", isEqualTo: uid)
        if listener == nil {
            listener = query.addSnapshotListener { [weak self] snapshot, _ in
                guard let snapshot else { return }
                Task { @MainActor in self?.apply(snapshot.documents, uid: uid) }
            }
        }
        if let docs = try? await query.getDocuments().documents { apply(docs, uid: uid) }
    }
    private func apply(_ docs: [QueryDocumentSnapshot], uid: String) {
        guard ownerUid == uid, Auth.auth().currentUser?.uid == uid else { return }
        keys = Set(docs.compactMap { doc in
            let data = doc.data()
            guard data["status"] as? String == "OPEN", let id = data["targetId"] as? String else { return nil }
            switch data["targetType"] as? String {
            case "short": return "shorts/\(id)"
            case "post": return "posts/\(id)"
            case "profile": return "users/\(id)"
            case "message":
                guard let parent = data["parentId"] as? String else { return nil }
                return "conversations/\(parent)/messages/\(id)"
            case "comment":
                guard let parent = data["parentId"] as? String, let collection = data["parentCollection"] as? String else { return nil }
                return "\(collection)/\(parent)/comments/\(id)"
            default: return nil
            }
        })
    }
}

struct ReportedContent<Content: View>: View {
    let key: String
    let fullscreen: Bool
    let content: () -> Content
    init(key: String, fullscreen: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.key = key
        self.fullscreen = fullscreen
        self.content = content
    }
    @ObservedObject private var reports = ReportVisibility.shared
    @State private var revealed = false

    var body: some View {
        if reports.contains(key) && !revealed {
            VStack(spacing: 10) {
                Image(systemName: "flag.fill").foregroundColor(AppColor.accent)
                Text("reported_collapsed_title").font(.subheadline.weight(.semibold))
                Text("reported_collapsed_body").font(.caption).multilineTextAlignment(.center)
                Button("reported_show") { revealed = true }.foregroundColor(AppColor.accent)
            }
            .foregroundColor(AppColor.textPrimary)
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14))
        } else if fullscreen {
            content().overlay(alignment: .top) {
                if reports.contains(key) {
                    Button("reported_hide") { revealed = false }
                        .font(.caption).foregroundColor(AppColor.accent)
                        .padding(10)
                        .background(AppColor.surface, in: Capsule())
                        .padding(.top, 180)
                }
            }
        } else {
            VStack(spacing: 8) {
                if reports.contains(key) {
                    Button("reported_hide") { revealed = false }
                        .font(.caption).foregroundColor(AppColor.accent)
                }
                content()
            }
        }
    }
}
