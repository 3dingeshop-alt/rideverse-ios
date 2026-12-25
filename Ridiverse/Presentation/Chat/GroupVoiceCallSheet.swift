import SwiftUI

/// Antippen eines Funk-Anrufs öffnet den Gruppenchat und tritt dem Funk bei.
@MainActor final class GroupVoiceCallRouter: ObservableObject {
    static let shared = GroupVoiceCallRouter()
    @Published var groupId: String?

    func open(_ id: String) {
        guard id.range(of: "^[A-Za-z0-9_-]{1,160}$", options: .regularExpression) != nil else { return }
        groupId = id
    }
}

private struct GroupVoiceCallSheet: ViewModifier {
    let myUid: String?
    @ObservedObject private var router = GroupVoiceCallRouter.shared

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { router.groupId != nil && myUid != nil }, set: { if !$0 { router.groupId = nil } })) {
            if let groupId = router.groupId {
                NavigationStack {
                    GroupChatView(groupId: groupId, joinsVoice: true)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { router.groupId = nil } } }
                }
                .id(groupId)
            }
        }
    }
}

extension View {
    func groupVoiceCallSheet(myUid: String?) -> some View { modifier(GroupVoiceCallSheet(myUid: myUid)) }
}
