import SwiftUI

/// Antippen einer Club-Chat-Mitteilung öffnet direkt den Chat dieses Clubs.
@MainActor final class ClubChatPushRouter: ObservableObject {
    static let shared = ClubChatPushRouter()
    @Published var clubId: String?

    func open(_ id: String) {
        guard id.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil else { return }
        clubId = id
    }
}

@MainActor private final class ClubChatPushModel: ObservableObject {
    @Published var ownerUid: String?
    @Published var loaded = false

    func load(_ clubId: String) async {
        ownerUid = (try? await ClubRepository().club(clubId))?.ownerUid
        loaded = true
    }
}

private struct ClubChatPushContent: View {
    let clubId: String
    let myUid: String?
    @StateObject private var model = ClubChatPushModel()

    var body: some View {
        Group {
            if model.loaded {
                ClubChatView(clubId: clubId, myUid: myUid, isOwner: myUid != nil && model.ownerUid == myUid)
            } else {
                ProgressView().tint(AppColor.accent)
            }
        }
        .task { await model.load(clubId) }
    }
}

private struct ClubChatPushSheet: ViewModifier {
    let myUid: String?
    @ObservedObject private var router = ClubChatPushRouter.shared

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { router.clubId != nil && myUid != nil }, set: { if !$0 { router.clubId = nil } })) {
            if let clubId = router.clubId {
                NavigationStack {
                    ClubChatPushContent(clubId: clubId, myUid: myUid)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { router.clubId = nil } } }
                }
                .id(clubId)
            }
        }
    }
}

extension View {
    func clubChatPushSheet(myUid: String?) -> some View { modifier(ClubChatPushSheet(myUid: myUid)) }
}
