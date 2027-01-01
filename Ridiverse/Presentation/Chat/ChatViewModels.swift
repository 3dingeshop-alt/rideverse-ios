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

/// Übersicht: angenommene Chats, eingehende und gesendete Anfragen, plus Gruppen.
@MainActor
final class ChatListViewModel: ObservableObject {
    @Published var chats: [Conversation] = []
    @Published var incoming: [Conversation] = []
    @Published var outgoing: [Conversation] = []
    @Published var groups: [ChatGroup] = []
    @Published var groupInvites: [ChatGroup] = []
    @Published var isLoading = true
    @Published var loadError: String?
    @Published var toast: String?
    /// Einladungen, die schon beantwortet sind und nur noch auf den Server warten (sofort ausgeblendet).
    @Published private(set) var answeredInvites: Set<String> = []

    private let repo = ChatRepository()
    private let groupRepo = ChatGroupRepository()
    private var listener: ListenerRegistration?
    private var groupListeners: [ListenerRegistration] = []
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
        if groupListeners.isEmpty {
            groupListeners = groupRepo.observeGroups(onChange: { [weak self] list in
                Task { @MainActor in
                    guard let self else { return }
                    self.groups = list.filter { $0.isMember(me) }
                    self.groupInvites = list.filter { $0.isInvited(me) }
                }
            })
        }
    }

    func stop() {
        listener?.remove()
        listener = nil
        groupListeners.forEach { $0.remove() }
        groupListeners = []
    }

    func accept(_ conversation: Conversation) async {
        do { try await repo.accept(id: conversation.id) } catch { toast = featureText("Annehmen fehlgeschlagen: ", "Could not accept: ") + error.localizedDescription }
    }

    func decline(_ conversation: Conversation) async {
        do { try await repo.decline(id: conversation.id) } catch { toast = featureText("Ablehnen fehlgeschlagen: ", "Could not decline: ") + error.localizedDescription }
    }

    func acceptGroup(_ group: ChatGroup) async {
        answeredInvites.insert(group.id)
        do { try await groupRepo.accept(id: group.id) }
        catch { toast = await GroupErrorMessages.accept(error, memberCount: group.members.count) }
        // Die Liste kennt den neuen Stand (oder der Versuch ist gescheitert und die Einladung kommt zurück).
        answeredInvites.remove(group.id)
    }

    func declineGroup(_ group: ChatGroup) async {
        answeredInvites.insert(group.id)
        do { try await groupRepo.decline(id: group.id) }
        catch { toast = featureText("Ablehnen fehlgeschlagen: ", "Could not decline: ") + error.localizedDescription }
        answeredInvites.remove(group.id)
    }
}

/// Kontakte, aus denen eine neue Gruppe gebildet werden kann: alle bereits angenommenen 1:1-Chats.
@MainActor
final class GroupCreateViewModel: ObservableObject {
    @Published var contacts: [ChatParticipant] = []
    @Published var selected: Set<String> = []
    @Published var busy = false
    @Published var error: String?
    @Published var createdGroupId: String?
    /// Gruppengrenze vom Server (nur Anzeige und Vorab-Begrenzung der Auswahl; durchgesetzt wird serverseitig).
    @Published private(set) var gates: PlusGates?

    private let repo = ChatRepository()
    private let groupRepo = ChatGroupRepository()
    private var listener: ListenerRegistration?
    private var myUid: String { repo.myUid ?? "" }

    /// Höchstzahl einzuladender Personen: Gruppengröße des Kontos minus Ersteller, nie mehr als `ChatGroup.maxInvites`.
    /// Ist das Limit noch unbekannt, wird nicht vorab begrenzt (der Server lehnt Überschreitungen mit GROUP_LIMIT ab).
    var maxInvites: Int {
        guard let limit = gates?.ownGroupLimit else { return ChatGroup.maxInvites }
        return min(ChatGroup.maxInvites, max(1, limit - 1))
    }

    /// true, wenn die Auswahl das Limit des Kontos erreicht hat (und das Limit bekannt ist).
    var selectionIsFull: Bool { gates?.ownGroupLimit != nil && selected.count >= maxInvites }

    func start() {
        loadGates(forceRefresh: false)
        guard listener == nil else { return }
        let me = myUid
        listener = repo.observeConversations(onChange: { [weak self] list in
            Task { @MainActor in self?.contacts = list.filter { $0.isAccepted }.map { $0.other(me) } }
        }, onError: { _ in })
    }

    func stop() { listener?.remove(); listener = nil }

    func toggle(_ uid: String) {
        if selected.contains(uid) { selected.remove(uid); return }
        guard selected.count < maxInvites else { return }
        selected.insert(uid)
    }

    func create(name: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await GroupAd.show()
        do {
            createdGroupId = try await groupRepo.createGroup(name: name, memberUids: Array(selected))
        } catch {
            let failure = GroupErrorMessages.create(error)
            self.error = failure.message
            if failure.limit != nil { loadGates(forceRefresh: true) }
        }
    }

    private func loadGates(forceRefresh: Bool) {
        Task { [weak self] in
            let loaded = try? await PlusGatesRepository.shared.gates(forceRefresh: forceRefresh)
            if let loaded { self?.gates = loaded }
        }
    }
}

/// Ein einzelner Gruppenchat, live aktualisiert. Gleiche Grundlogik wie ChatThreadViewModel.
@MainActor
final class GroupChatViewModel: ObservableObject {
    let groupId: String

    @Published var group: ChatGroup?
    @Published var messages: [ChatMessage]?
    @Published var outbox: [ChatOutgoing] = []
    @Published var errorToast: String?
    @Published var reportToast: String?
    @Published var left = false
    private var sendChain: Task<Void, Never>?
    private var outboxRestored = false

    private let repo = ChatGroupRepository()
    private var groupListener: ListenerRegistration?
    private var messagesListener: ListenerRegistration?

    var myUid: String { repo.myUid ?? "" }
    var isCreator: Bool { !myUid.isEmpty && group?.createdBy == myUid }

    init(groupId: String) { self.groupId = groupId }

    private var storeKey: String { "group-" + groupId }

    func start() async {
        restoreOutbox()
        // Nicht darauf warten: Der Verlauf soll auch bei schlechtem Netz sofort aus dem Speicher kommen.
        Task { await ReportVisibility.shared.refresh() }
        guard groupListener == nil else { return }
        let id = groupId
        groupListener = repo.observeGroup(id: id, onChange: { [weak self] group in
            Task { @MainActor in
                guard let self else { return }
                self.group = group
                if let group, group.isMember(self.myUid), group.isUnread(for: self.myUid) { await self.repo.markRead(id: id) }
            }
        }, onError: { [weak self] error in Task { @MainActor in self?.errorToast = error.localizedDescription } })
        messagesListener = repo.observeMessages(id: id, onChange: { [weak self] list in
            Task { @MainActor in self?.messages = list; self?.dropDelivered(list) }
        }, onError: { [weak self] error in
            Task { @MainActor in self?.messages = []; self?.errorToast = error.localizedDescription }
        })
    }

    func stop() {
        groupListener?.remove(); messagesListener?.remove()
        groupListener = nil; messagesListener = nil
    }

    /// Die Nachricht erscheint sofort; gesendet wird der Reihe nach im Hintergrund.
    @discardableResult func send(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        enqueue(ChatOutgoing(text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
        return true
    }

    func enqueue(_ item: ChatOutgoing) {
        if let index = outbox.firstIndex(where: { $0.id == item.id }) { outbox[index].failed = false }
        else { outbox.append(item) }
        let sender = myUid, chat = storeKey
        ChatOutboxStore.begin(item, uid: sender, chat: chat)
        let previous = sendChain
        // Starke Referenz mit Absicht: Auch wer den Chat sofort schließt, verliert die Nachricht nicht.
        sendChain = Task {
            await previous?.value
            guard self.outbox.contains(where: { $0.id == item.id }), self.myUid == sender else { return }
            do {
                try await self.repo.sendMessage(groupId: self.groupId, text: item.text, messageId: item.id)
                self.outbox.removeAll { $0.id == item.id }
                ChatOutboxStore.remove(item.id, uid: sender, chat: chat)
            } catch {
                ChatOutboxStore.failed(item)
                if let index = self.outbox.firstIndex(where: { $0.id == item.id }) { self.outbox[index].failed = true }
                self.errorToast = error.localizedDescription
            }
        }
    }

    func discard(_ item: ChatOutgoing) {
        outbox.removeAll { $0.id == item.id }
        ChatOutboxStore.remove(item.id, uid: myUid, chat: storeKey)
    }

    /// Nicht gesendete Nachrichten aus einem früheren Start wieder zeigen.
    private func restoreOutbox() {
        guard !outboxRestored else { return }
        outboxRestored = true
        let known = Set(outbox.map(\.id))
        outbox = ChatOutboxStore.load(uid: myUid, chat: storeKey).filter { !known.contains($0.id) } + outbox
    }

    /// Steht eine wiederhergestellte Nachricht schon im Verlauf, kam sie doch noch an.
    private func dropDelivered(_ list: [ChatMessage]) {
        let known = Set(list.map(\.id))
        for item in outbox where item.restored && item.failed && known.contains(item.id) { discard(item) }
    }

    /// Noch nicht im Verlauf angekommen (Firestore zeigt eigene Schreibvorgänge sofort – dann nicht doppelt anzeigen).
    var waiting: [ChatOutgoing] {
        let known = Set((messages ?? []).map(\.id))
        return outbox.filter { !known.contains($0.id) }
    }

    func sendLocation(lat: Double, lng: Double) async {
        do { try await repo.shareLocation(groupId: groupId, lat: lat, lng: lng) } catch { errorToast = error.localizedDescription }
    }

    func accept() async {
        do { try await repo.accept(id: groupId) } catch { errorToast = await GroupErrorMessages.accept(error, memberCount: group?.members.count ?? 0) }
    }

    func decline() async {
        do { try await repo.decline(id: groupId); left = true } catch { errorToast = featureText("Ablehnen fehlgeschlagen: ", "Could not decline: ") + error.localizedDescription }
    }

    func leaveGroup() async {
        do { try await repo.leave(id: groupId); left = true } catch { errorToast = error.localizedDescription }
    }

    func deleteMessage(_ message: ChatMessage) async {
        guard message.senderUid == myUid else { return }
        do { _ = try await Functions.functions(region: "europe-west3").httpsCallable("deleteOwnMessage").call(["groupId": groupId, "messageId": message.id]) }
        catch { errorToast = error.localizedDescription }
    }

    func reportMessage(_ message: ChatMessage) async {
        guard let reason = await ReportReasonPrompt.ask() else { return }
        do {
            try await FeedRepository().reportMessage(id: message.id, conversationId: groupId, isGroup: true, reason: reason)
            ReportVisibility.shared.mark("groups/\(groupId)/messages/\(message.id)")
            reportToast = NSLocalizedString("reported_sent", comment: "Report submitted")
        } catch { errorToast = error.localizedDescription }
    }
}

/// Ein einzelner Chat mit [otherUid], live aktualisiert.
@MainActor
final class ChatThreadViewModel: ObservableObject {
    let otherUid: String

    @Published var conversation: Conversation?
    @Published var messages: [ChatMessage]?
    @Published var other: ChatParticipant
    @Published var outbox: [ChatOutgoing] = []
    private var sendChain: Task<Void, Never>?
    private var outboxRestored = false
    @Published var errorToast: String?
    @Published var reportToast: String?
    /// V3: Ende-zu-Ende-Verschlüsselung aktiv (beide erwachsen, beide mit V3-Schlüssel). Steuert Hinweis und Senden.
    @Published var e2eActive = false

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

    private var storeKey: String { "chat-" + otherUid }

    func start() async {
        restoreOutbox()
        // V3: eigenen Schlüssel veröffentlichen und den der anderen Person holen; danach Nachrichten neu zeichnen (entschlüsselt).
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ChatE2E.shared.ensurePublished()
            self.e2eActive = await ChatE2E.shared.prepare(peerUid: self.otherUid)
            self.objectWillChange.send()
        }
        // Nicht darauf warten: Der Verlauf soll auch bei schlechtem Netz sofort aus dem Speicher kommen.
        Task { await ReportVisibility.shared.refresh() }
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
                    Task { @MainActor in self?.messages = list; self?.dropDelivered(list) }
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
        guard let reason = await ReportReasonPrompt.ask() else { return }
        do {
            // V3: Bei verschlüsselten Nachrichten sieht die Moderation nur Chiffretext – die meldende Person gibt den
            // entschlüsselten Text bewusst mit (der Meldegrund fasst serverseitig höchstens 300 Zeichen).
            var fullReason = reason
            if ChatE2E.isEncrypted(message.text), let plain = ChatE2E.shared.open(message.text) {
                fullReason = String((reason + " | " + featureText("Inhalt (entschlüsselt): ", "Content (decrypted): ") + plain).prefix(300))
            }
            try await FeedRepository().reportMessage(id: message.id, conversationId: conversationId, reason: fullReason)
            ReportVisibility.shared.mark("conversations/\(conversationId)/messages/\(message.id)")
            reportToast = NSLocalizedString("reported_sent", comment: "Report submitted")
        } catch { errorToast = error.localizedDescription }
    }

    /// Die Nachricht erscheint sofort; gesendet wird der Reihe nach im Hintergrund.
    @discardableResult func send(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if e2eActive, !ChatE2E.fits(trimmed) {
            // Lange Texte gehen als mehrere verschlüsselte Nachrichten hinaus, nie unverschlüsselt. Eine offene Anfrage erlaubt nur eine.
            guard conversation?.status == Conversation.statusAccepted else { errorToast = Self.tooLongToEncrypt; return false }
            ChatE2E.parts(trimmed).forEach { enqueue(ChatOutgoing(text: $0)) }
            return true
        }
        enqueue(ChatOutgoing(text: trimmed))
        return true
    }

    private static var tooLongToEncrypt: String {
        featureText("Die Nachricht ist für eine verschlüsselte Anfrage zu lang. Bitte kürze sie.", "The message is too long for an encrypted request. Please shorten it.")
    }

    func enqueue(_ item: ChatOutgoing) {
        if let index = outbox.firstIndex(where: { $0.id == item.id }) { outbox[index].failed = false }
        else { outbox.append(item) }
        let sender = myUid, chat = storeKey
        ChatOutboxStore.begin(item, uid: sender, chat: chat)
        let previous = sendChain
        // Starke Referenz mit Absicht: Auch wer den Chat sofort schließt, verliert die Nachricht nicht.
        sendChain = Task {
            await previous?.value
            guard self.outbox.contains(where: { $0.id == item.id }), self.myUid == sender else { return }
            do {
                if self.e2eActive, !ChatE2E.fits(item.text) {
                    throw NSError(domain: "ChatE2E", code: 1, userInfo: [NSLocalizedDescriptionKey: Self.tooLongToEncrypt])
                }
                if self.e2eActive, let sealed = await ChatE2E.shared.seal(item.text, peerUid: self.otherUid) {
                    try await self.repo.sendSealed(to: self.otherUid, sealed: sealed, messageId: item.id)
                } else {
                    try await self.repo.send(to: self.otherUid, text: item.text, messageId: item.id)
                }
                self.outbox.removeAll { $0.id == item.id }
                ChatOutboxStore.remove(item.id, uid: sender, chat: chat)
            } catch {
                ChatOutboxStore.failed(item)
                if let index = self.outbox.firstIndex(where: { $0.id == item.id }) { self.outbox[index].failed = true }
                self.errorToast = error.localizedDescription
            }
        }
    }

    func discard(_ item: ChatOutgoing) {
        outbox.removeAll { $0.id == item.id }
        ChatOutboxStore.remove(item.id, uid: myUid, chat: storeKey)
    }

    /// Nicht gesendete Nachrichten aus einem früheren Start wieder zeigen.
    private func restoreOutbox() {
        guard !outboxRestored else { return }
        outboxRestored = true
        let known = Set(outbox.map(\.id))
        outbox = ChatOutboxStore.load(uid: myUid, chat: storeKey).filter { !known.contains($0.id) } + outbox
    }

    /// Steht eine wiederhergestellte Nachricht schon im Verlauf, kam sie doch noch an.
    private func dropDelivered(_ list: [ChatMessage]) {
        let known = Set(list.map(\.id))
        for item in outbox where item.restored && item.failed && known.contains(item.id) { discard(item) }
    }

    /// Noch nicht im Verlauf angekommen (Firestore zeigt eigene Schreibvorgänge sofort – dann nicht doppelt anzeigen).
    var waiting: [ChatOutgoing] {
        let known = Set((messages ?? []).map(\.id))
        return outbox.filter { !known.contains($0.id) }
    }

    func accept() async {
        do { try await repo.accept(id: conversationId) } catch { errorToast = featureText("Annehmen fehlgeschlagen: ", "Could not accept: ") + error.localizedDescription }
    }

    func decline() async {
        do { try await repo.decline(id: conversationId) } catch { errorToast = featureText("Ablehnen fehlgeschlagen: ", "Could not decline: ") + error.localizedDescription }
    }

    /// Einmaliges Standort-Teilen (siehe ChatRepository.shareLocation).
    func sendLocation(lat: Double, lng: Double) async {
        do { try await repo.shareLocation(to: otherUid, lat: lat, lng: lng) } catch { errorToast = error.localizedDescription }
    }
}
