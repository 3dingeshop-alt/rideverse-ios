import Foundation
import FirebaseFunctions
import FirebaseFirestore

/// Zähler für den Nachrichten-Knopf im Feed: ungelesene Chats + offene Anfragen an mich.
@MainActor
final class ChatBadgeViewModel: ObservableObject {
    @Published var count = 0

    private let repo = ChatRepository()
    private var listener: ListenerRegistration?

    func start() {
        guard listener == nil, let me = repo.myUid else { return }
        listener = repo.observeConversations(onChange: { [weak self] list in
            Task { @MainActor in
                self?.count = list.filter { ($0.isPending && $0.requestedTo == me) || ($0.isAccepted && $0.isUnread(for: me)) }.count
            }
        }, onError: { _ in })
    }

    func stop() {
        listener?.remove()
        listener = nil
    }
}

/// Übersicht: angenommene Chats, eingehende und gesendete Anfragen.
@MainActor
final class ChatListViewModel: ObservableObject {
    @Published var chats: [Conversation] = []
    @Published var incoming: [Conversation] = []
    @Published var outgoing: [Conversation] = []
    @Published var isLoading = true
    @Published var loadError: String?
    @Published var toast: String?

    private let repo = ChatRepository()
    private var listener: ListenerRegistration?
    var myUid: String { repo.myUid ?? "" }

    func start() {
        guard listener == nil else { return }
        let me = myUid
        listener = repo.observeConversations(onChange: { [weak self] list in
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false
                self.loadError = nil
                self.chats = list.filter { $0.isAccepted }
                self.incoming = list.filter { !$0.isAccepted && $0.requestedTo == me }
                self.outgoing = list.filter { !$0.isAccepted && $0.requestedBy == me }
            }
        }, onError: { [weak self] error in
            Task { @MainActor in
                self?.isLoading = false
                self?.loadError = error.localizedDescription
            }
        })
        if listener == nil { isLoading = false }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    func accept(_ conversation: Conversation) async {
        do { try await repo.accept(id: conversation.id) } catch { toast = "Annehmen fehlgeschlagen: \(error.localizedDescription)" }
    }

    func decline(_ conversation: Conversation) async {
        do { try await repo.decline(id: conversation.id) } catch { toast = "Ablehnen fehlgeschlagen: \(error.localizedDescription)" }
    }
}

/// Ein einzelner Chat mit [otherUid], live aktualisiert.
@MainActor
final class ChatThreadViewModel: ObservableObject {
    let otherUid: String

    @Published var conversation: Conversation?
    @Published var messages: [ChatMessage]?
    @Published var other: ChatParticipant
    @Published var isSending = false
    @Published var errorToast: String?
    @Published var reportToast: String?

    private let repo = ChatRepository()
    private let auth = AuthRepository()
    private var conversationListener: ListenerRegistration?
    private var messagesListener: ListenerRegistration?

    var myUid: String { repo.myUid ?? "" }
    var conversationId: String { Conversation.id(myUid, otherUid) }

    init(otherUid: String) {
        self.otherUid = otherUid
        self.other = ChatParticipant(uid: otherUid)
    }

    func start() async {
        await ReportVisibility.shared.refresh()
        if conversationListener == nil {
            let id = conversationId
            conversationListener = repo.observeConversation(id: id, onChange: { [weak self] conversation in
                Task { @MainActor in
                    guard let self else { return }
                    self.conversation = conversation
                    if self.other.username.isEmpty, let info = conversation?.participantInfo[self.otherUid] {
                        self.other = info
                    }
                    if let conversation, conversation.isUnread(for: self.myUid) {
                        await self.repo.markRead(id: id)
                    }
                }
            }, onError: { [weak self] error in
                Task { @MainActor in self?.errorToast = error.localizedDescription }
            })
            messagesListener = repo.observeMessages(
                id: id,
                onChange: { [weak self] list in
                    Task { @MainActor in self?.messages = list }
                },
                onError: { [weak self] error in
                    Task { @MainActor in
                        self?.messages = []
                        self?.errorToast = error.localizedDescription
                    }
                }
            )
        }
        if let user = try? await auth.getUserById(uid: otherUid) {
            other = ChatParticipant(uid: otherUid, username: user.username, avatarUrl: user.avatarUrl, isVerified: user.isVerified)
        }
    }

    func stop() {
        conversationListener?.remove()
        messagesListener?.remove()
        conversationListener = nil
        messagesListener = nil
    }

    func deleteMessage(_ message: ChatMessage) async {
        guard message.senderUid == myUid else {return}
        do {_ = try await Functions.functions(region:"europe-west3").httpsCallable("deleteOwnMessage").call(["conversationId":conversationId,"messageId":message.id])}
        catch {errorToast=error.localizedDescription}
    }

    func reportMessage(_ message: ChatMessage) async {
        do {
            try await FeedRepository().reportMessage(id: message.id, conversationId: conversationId)
            ReportVisibility.shared.mark("conversations/\(conversationId)/messages/\(message.id)")
            reportToast = NSLocalizedString("reported_sent", comment: "Report submitted")
        } catch { errorToast = error.localizedDescription }
    }

    /// Gibt true zurück, wenn gesendet wurde (dann wird das Eingabefeld geleert).
    func send(_ text: String) async -> Bool {
        guard !isSending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        isSending = true
        defer { isSending = false }
        do {
            try await repo.send(to: otherUid, text: text)
            return true
        } catch {
            errorToast = error.localizedDescription
            return false
        }
    }

    func accept() async {
        do { try await repo.accept(id: conversationId) } catch { errorToast = "Annehmen fehlgeschlagen: \(error.localizedDescription)" }
    }

    func decline() async {
        do { try await repo.decline(id: conversationId) } catch { errorToast = "Ablehnen fehlgeschlagen: \(error.localizedDescription)" }
    }
}
