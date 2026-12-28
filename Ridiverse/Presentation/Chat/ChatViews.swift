import SwiftUI

/// Übersicht: Chats und Chat-Anfragen.
struct ChatListView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar: TabBarHider
    @StateObject private var vm = ChatListViewModel()
    @State private var tab: Tab = .all
    @State private var query = ""
    /// `true` = Tab „Postfach“ mit Story-Reihe; `false` = aus dem Menü geöffnet (Leiste ausgeblendet).
    private let asTab: Bool

    init(asTab: Bool = false) {
        self.asTab = asTab
        _hidesTabBar = StateObject(wrappedValue: TabBarHider(active: !asTab))
    }

    /// V3-Filter wie WhatsApp: Alle · Ungelesen · Gruppen · Anfragen.
    enum Tab: Hashable {
        case all, unread, groups, requests
    }

    /// Ein Eintrag der gemeinsamen, nach Zeit sortierten Liste (Gruppen und 1:1-Chats gemischt wie bei WhatsApp).
    private enum Entry: Identifiable {
        case group(ChatGroup)
        case chat(Conversation)
        var id: String { switch self { case .group(let g): return "g:" + g.id; case .chat(let c): return "c:" + c.id } }
        var sortKey: Int64 { switch self { case .group(let g): return g.sortKey; case .chat(let c): return c.sortKey } }
    }

    private var openInvites: [ChatGroup] { vm.groupInvites.filter { !vm.answeredInvites.contains($0.id) } }
    private var requestCount: Int { vm.incoming.filter { !$0.isDeclined }.count + openInvites.count }

    private var entries: [Entry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groups = vm.groups.filter { group in
            (tab == .all || tab == .groups || (tab == .unread && group.isUnread(for: vm.myUid)))
                && (needle.isEmpty || group.name.lowercased().contains(needle))
        }.map(Entry.group)
        let chats = vm.chats.filter { chat in
            (tab == .all || (tab == .unread && chat.isUnread(for: vm.myUid)))
                && (needle.isEmpty || chat.other(vm.myUid).username.lowercased().contains(needle))
        }.map(Entry.chat)
        return (groups + chats).sorted { $0.sortKey > $1.sortKey }
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            VStack(spacing: RVSpacing.s) {
                if asTab { InboxStoryRow() }
                ActivityInboxRow().padding(.horizontal, RVSpacing.l)
                RVSearchField(placeholder: featureText("Suchen", "Search"), text: $query)
                    .padding(.horizontal, RVSpacing.l)
                RVFilterBar(options: [
                    (Tab.all, featureText("Alle", "All")),
                    (Tab.unread, featureText("Ungelesen", "Unread")),
                    (Tab.groups, featureText("Gruppen", "Groups")),
                    (Tab.requests, requestCount == 0 ? featureText("Anfragen", "Requests") : featureText("Anfragen", "Requests") + " \(requestCount)"),
                ], selection: $tab)

                // Offene Anfragen nicht hinter dem Filter verstecken.
                if tab == .all && requestCount > 0 {
                    Button { tab = .requests } label: {
                        RVListRow(icon: "envelope.badge", title: featureText("Neue Anfragen", "New requests"), badge: "\(requestCount)")
                    }
                    .buttonStyle(RVPressStyle(scale: 0.98))
                    .padding(.horizontal, RVSpacing.l)
                }

                if vm.isLoading {
                    ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = vm.loadError {
                    ErrorStateView(message: error)
                } else if tab == .requests {
                    requestsList
                } else {
                    chatsList
                }
            }
            .padding(.top, RVSpacing.xs)
        }
        // V3: großer Titel wie WhatsApp „Chats“.
        .navigationTitle(asTab ? featureText("Postfach", "Inbox") : "Chats")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink { NewGroupView() } label: {
                    Image(systemName: "square.and.pencil").font(.body.weight(.semibold)).foregroundColor(AppColor.accent)
                        .frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel(featureText("Gruppe erstellen", "Create group"))
            }
        }
        .toast($vm.toast, isError: true)
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
    }

    @ViewBuilder
    private var chatsList: some View {
        let list = entries
        if list.isEmpty {
            EmptyStateView(
                message: query.isEmpty
                    ? (tab == .unread ? featureText("Alles gelesen.", "All caught up.") : featureText("Noch keine Chats. Öffne ein Profil und tippe auf „Nachricht“, um jemandem zu schreiben.", "No chats yet. Open a profile and tap “Message” to write to someone."))
                    : featureText("Keine Treffer.", "No results."),
                systemImage: tab == .unread ? "checkmark.bubble" : "bubble.left.and.bubble.right"
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list) { entry in
                        switch entry {
                        case .group(let group):
                            NavigationLink { GroupChatView(groupId: group.id) } label: {
                                GroupRow(group: group, myUid: vm.myUid)
                            }
                            .buttonStyle(RVPressStyle(scale: 0.98))
                        case .chat(let conversation):
                            NavigationLink {
                                ChatView(otherUid: conversation.otherUid(vm.myUid))
                            } label: {
                                ConversationRow(conversation: conversation, myUid: vm.myUid)
                            }
                            .buttonStyle(RVPressStyle(scale: 0.98))
                        }
                    }
                }
                .padding(.bottom, RVSpacing.xxl)
            }
        }
    }

    @ViewBuilder
    private var requestsList: some View {
        if vm.incoming.isEmpty && vm.outgoing.isEmpty && openInvites.isEmpty {
            EmptyStateView(message: "Keine Chat-Anfragen.", systemImage: "envelope.badge")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(openInvites) { group in
                        GroupInviteCard(group: group, vm: vm)
                    }
                    ForEach(vm.incoming) { conversation in
                        RequestCard(conversation: conversation, myUid: vm.myUid, vm: vm)
                    }
                    if !vm.outgoing.isEmpty {
                        Text("GESENDET")
                            .font(.footnote)
                            .foregroundColor(AppColor.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 6)
                        ForEach(vm.outgoing) { conversation in
                            NavigationLink {
                                ChatView(otherUid: conversation.otherUid(vm.myUid))
                            } label: {
                                ConversationRow(conversation: conversation, myUid: vm.myUid)
                            }
                            .buttonStyle(RVPressStyle(scale: 0.98))
                        }
                    }
                }
            }
        }
    }
}

private struct ConversationRow: View {
    let conversation: Conversation
    let myUid: String

    private var unread: Bool { conversation.isAccepted && conversation.isUnread(for: myUid) }
    /// Gewinner-Chat des Adventskalenders: komplett rot.
    private var marked: Bool { conversation.highlightFor == myUid }

    private var preview: String {
        if conversation.isPending && conversation.requestedBy == myUid { return "Anfrage gesendet – wartet auf Antwort" }
        if conversation.isDeclined && conversation.requestedBy == myUid { return "Anfrage abgelehnt" }
        if conversation.lastMessageSenderUid == myUid { return "Du: \(conversation.lastMessageText)" }
        return conversation.lastMessageText
    }

    var body: some View {
        let other = conversation.other(myUid)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AuthorAvatar(avatarUrl: other.avatarUrl, username: other.username, size: 50)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        UsernameLabel(username: other.username, isVerified: other.isVerified, font: .headline, color: marked ? .white : AppColor.textPrimary, prefix: "",uid:other.uid)
                        Spacer(minLength: 8)
                        Text(chatTimeLabel(conversation.sortKey))
                            .font(unread ? .subheadline.weight(.semibold) : .subheadline)
                            // V3 (wie WhatsApp): Zeit in Akzentfarbe, solange ungelesen.
                            .foregroundColor(marked ? .white.opacity(0.85) : (unread ? AppColor.accent : AppColor.textSecondary))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: RVSpacing.xs) {
                        // V3: Lesestatus der eigenen letzten Nachricht direkt in der Liste (aus vorhandenem readAt, keine Zusatzabfrage).
                        if conversation.isAccepted && conversation.lastMessageSenderUid == myUid && !marked {
                            ChatReadStatusIcon(status: ChatReadStatus.of(messageAt: conversation.lastMessageAtEpochMillis, otherReadAt: conversation.readAt[conversation.otherUid(myUid)]))
                        }
                        Text(preview)
                            .font(unread ? .subheadline.weight(.semibold) : .subheadline)
                            .foregroundColor(marked ? .white : (unread ? AppColor.textPrimary : AppColor.textSecondary))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if unread {
                            Circle().fill(AppColor.accent).frame(width: 10, height: 10)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(marked ? AppColor.signal : Color.clear)
            .contentShape(Rectangle())
            Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, 78)
        }
    }
}

private struct RequestCard: View {
    let conversation: Conversation
    let myUid: String
    @ObservedObject var vm: ChatListViewModel

    var body: some View {
        let other = conversation.other(myUid)
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                ChatView(otherUid: conversation.otherUid(myUid))
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        AuthorAvatar(avatarUrl: other.avatarUrl, username: other.username, size: 50)
                        VStack(alignment: .leading, spacing: 2) {
                            UsernameLabel(username: other.username, isVerified: other.isVerified,uid:other.uid, showHandle: true)
                            Text(conversation.isDeclined ? "Abgelehnt – du kannst die Anfrage trotzdem annehmen." : "möchte dir eine Nachricht schicken")
                                .font(.footnote)
                                .foregroundColor(AppColor.textSecondary)
                        }
                        Spacer(minLength: 6)
                        Text(chatTimeLabel(conversation.createdAtEpochMillis))
                            .font(.footnote)
                            .foregroundColor(AppColor.textSecondary)
                    }
                    if !conversation.lastMessageText.isEmpty {
                        Text("„\(conversation.lastMessageText)“")
                            .font(.subheadline)
                            .foregroundColor(AppColor.textPrimary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .buttonStyle(RVPressStyle(scale: 0.98))
            HStack(spacing: 10) {
                if !conversation.isDeclined {
                    RidiverseSecondaryButton(title: "Ablehnen", isDestructive: true) {
                        Task { await vm.decline(conversation) }
                    }
                }
                RidiversePrimaryButton(title: "Annehmen") {
                    Task { await vm.accept(conversation) }
                }
            }
        }
        // Flache Listenzeile wie Chats und Feed: kein Kartenhintergrund, feine Trennlinie.
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }
}

/// Ein Chatverlauf in Echtzeit. Neue Kontakte: die erste Nachricht wird als Chat-Anfrage gesendet.
struct ChatView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @State private var deletingMessage:ChatMessage?
    @StateObject private var vm: ChatThreadViewModel
    @State private var draft = ""

    init(otherUid: String) {
        _vm = StateObject(wrappedValue: ChatThreadViewModel(otherUid: otherUid))
    }

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 0) {
                messageArea
                bottomBar
            }
        }
        .navigationTitle(vm.other.username.isEmpty ? "Chat" : "@\(vm.other.username)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    UserProfileView(uid: vm.otherUid)
                } label: {
                    AuthorAvatar(avatarUrl: vm.other.avatarUrl, username: vm.other.username.isEmpty ? "?" : vm.other.username, size: 32)
                }
            }
        }
        .toast($vm.errorToast, isError: true)
        .toast($vm.reportToast)
        .task { await vm.start() }
        .onDisappear { vm.stop() }
    }

    @ViewBuilder
    private var messageArea: some View {
        if let messages = vm.messages {
            if messages.isEmpty && vm.outbox.isEmpty {
                EmptyStateView(
                    message: "Schreib @\(vm.other.username) eine Nachricht. Die erste Nachricht wird als Chat-Anfrage gesendet – erst wenn sie angenommen wird, könnt ihr frei schreiben.",
                    systemImage: "bubble.left.and.bubble.right"
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            let times = messages.map(\.createdAtEpochMillis)
                            if vm.e2eActive { ChatE2EBanner() }
                            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                                if ChatDay.startsNewDay(times, at: index) { ChatDaySeparator(millis: message.createdAtEpochMillis) }
                                ReportedContent(key: "conversations/\(vm.conversationId)/messages/\(message.id)") {
                                MessageBubble(message: message, isMine: message.senderUid == vm.myUid,
                                              readStatus: message.senderUid == vm.myUid ? ChatReadStatus.of(messageAt: message.createdAtEpochMillis, otherReadAt: vm.conversation?.readAt[vm.otherUid]) : nil)
                                    .confirmationDialog(featureText("Nachricht für beide löschen?","Delete message for both?"),isPresented:Binding(get:{deletingMessage?.id == message.id},set:{if !$0 {deletingMessage=nil}}),titleVisibility:.visible) {
                                        Button(featureText("Löschen","Delete"),role:.destructive){deletingMessage=nil;Task{await vm.deleteMessage(message)}}
                                        Button(featureText("Abbrechen","Cancel"),role:.cancel){deletingMessage=nil}
                                    }
                                    .contextMenu {
                                        if message.senderUid == vm.myUid {
                                            Button(role:.destructive) {deletingMessage=message} label:{Label(featureText("Für beide löschen","Delete for both"),systemImage:"trash")}
                                        }
                                        if message.senderUid != vm.myUid {
                                            Button { Task { await vm.reportMessage(message) } } label: { Label("Nachricht melden", systemImage: "flag") }
                                        }
                                    }
                                }
                                    .id(message.id)
                            }
                            ForEach(vm.waiting) { item in
                                ChatOutgoingBubble(item: item, retry: { vm.enqueue(item) }, discard: { vm.discard(item) })
                                    .id(item.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                    }
                    .onAppear { scrollToBottom(proxy, messages) }
                    .onChange(of: messages.last?.id) { _ in scrollToBottom(proxy, messages) }
                    .onChange(of: vm.outbox.count) { _ in
                        if let id = vm.waiting.last?.id { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) } }
                    }
                }
            }
        } else {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, _ messages: [ChatMessage]) {
        guard let last = messages.last else { return }
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) }
    }

    @ViewBuilder
    private var bottomBar: some View {
        let me = vm.myUid
        if vm.conversation?.isSystemConversation == true {
            infoBar(featureText("Systemmitteilung · Antworten sind nicht möglich.","System notice · Replies are unavailable."))
        } else if let conversation = vm.conversation, conversation.isPending, conversation.requestedTo == me {
            VStack(spacing: 10) {
                Text(String(format: NSLocalizedString("chat_request_decision_bar_text", comment: "Chat request notice"), vm.other.username))
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    RidiverseSecondaryButton(title: "Ablehnen", isDestructive: true) { Task { await vm.decline() } }
                    RidiversePrimaryButton(title: "Annehmen") { Task { await vm.accept() } }
                }
            }
            .padding(16)
            .background(AppColor.glassTint)
        } else if let conversation = vm.conversation, conversation.isPending, conversation.requestedBy == me {
            infoBar("Anfrage gesendet. Du kannst weiterschreiben, sobald @\(vm.other.username) sie annimmt.")
        } else if let conversation = vm.conversation, conversation.isDeclined, conversation.requestedBy == me {
            infoBar("@\(vm.other.username) hat deine Chat-Anfrage abgelehnt.")
        } else {
            HStack(spacing: 10) {
                if vm.conversation?.isAccepted == true { ChatPhotoButton(conversationId:vm.conversationId,onError:{vm.errorToast=$0}) }
                LocationShareButton(enabled: true, onLocation: { lat, lng in Task { await vm.sendLocation(lat: lat, lng: lng) } }, onError: { vm.errorToast = $0 }, onLive: { until in Task { @MainActor in vm.send(featureText("📍 Ich teile meinen Live-Standort bis ", "📍 I am sharing my live location until ") + Date(timeIntervalSince1970: until / 1000).formatted(date: .omitted, time: .shortened) + featureText(" (Freunde-Karte).", " (friends map).")) } })
                TextField(vm.conversation == nil ? featureText("Chat-Anfrage schreiben …", "Write a chat request …") : featureText("Nachricht", "Message"), text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.body)
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, 9)
                    .background(AppColor.surfaceRaised)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .onChange(of: draft) { value in
                        if value.count > ChatMessage.maxLength { draft = String(value.prefix(ChatMessage.maxLength)) }
                    }
                // Die erste Nachricht eröffnet die Anfrage; bis sie durch ist, folgt keine zweite.
                let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !(vm.conversation == nil && vm.outbox.contains { !$0.failed })
                Button {
                    if vm.send(draft) {
                        draft = ""
                        RVHaptic.light()
                    }
                } label: {
                    ZStack {
                        Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundColor(AppColor.onBrand)
                    }
                    .frame(width: 38, height: 38)
                    .background(AppColor.pulse, in: Circle())
                    .contentShape(Rectangle())
                    // V3: Senden-Knopf erscheint federnd, sobald Text da ist (wie WhatsApp/iMessage).
                    .scaleEffect(canSend ? 1 : 0.82)
                    .opacity(canSend ? 1 : 0.45)
                    .animation(RVMotion.press, value: canSend)
                }
                .disabled(!canSend)
                .accessibilityLabel(Text(featureText("Senden", "Send")))
            }
            .padding(.horizontal, RVSpacing.m)
            .padding(.vertical, RVSpacing.s + 2)
            .background(.ultraThinMaterial)
        }
    }

    private func infoBar(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundColor(AppColor.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(AppColor.glassTint)
    }
}

/// Gemeinsame Nachrichten-Blase für 1:1-Chats und Gruppen (Pendant zu MessageBubble in ChatScreens.kt).
struct MessageBubble: View {
    let message: ChatMessage
    let isMine: Bool
    /// V3: nur im 1:1-Chat für eigene Nachrichten gesetzt (Gruppen: nil).
    var readStatus: ChatReadStatus? = nil

    /// V3: Text, wie er angezeigt wird (verschlüsselte Nachrichten werden vorher im ViewModel entschlüsselt).
    private var shownText: String { ChatE2E.displayText(message.text) }

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 56) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                if let photoId = message.photoId {
                    ChatPhotoBubble(id:photoId,expiresAt:message.photoExpiresAt)
                    meta(onBubble: false).padding(.horizontal, 6)
                } else if let location = message.location {
                    LocationShareBubble(lat: location.lat, lng: location.lng, label: featureText("In Karten öffnen", "Open in Maps"))
                    meta(onBubble: false).padding(.horizontal, 6)
                } else {
                    // V3 wie WhatsApp: Uhrzeit und Haken unten rechts IN der Blase; runde Blase, eigene in Akzentfarbe.
                    // Kurze Nachricht: Uhrzeit und Haken in derselben Zeile, sonst darunter rechtsbündig.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .lastTextBaseline, spacing: RVSpacing.s) {
                            bubbleText
                            meta(onBubble: isMine).fixedSize()
                        }
                        VStack(alignment: .trailing, spacing: 3) {
                            bubbleText
                            meta(onBubble: isMine)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background(isMine ? AppColor.pulse : AppColor.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            if !isMine { Spacer(minLength: 56) }
        }
    }

    private var bubbleText: some View {
        HStack(alignment: .firstTextBaseline, spacing: RVSpacing.xs) {
            if ChatE2E.isEncrypted(message.text) {
                Image(systemName: "lock.fill").font(.caption2).foregroundColor(isMine ? AppColor.onBrand.opacity(0.7) : AppColor.textSecondary)
            }
            Text(shownText)
                .font(.body)
                .foregroundColor(isMine ? AppColor.onBrand : AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func meta(onBubble: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RVSpacing.xs) {
            Text(chatTimeLabel(message.createdAtEpochMillis))
                .font(.caption2)
                .foregroundColor(onBubble ? AppColor.onBrand.opacity(0.75) : AppColor.textSecondary)
            if let readStatus { ChatReadStatusIcon(status: readStatus, onBubble: onBubble) }
        }
    }
}
