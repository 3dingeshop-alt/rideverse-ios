import SwiftUI

/// Nachrichten-Knopf in der Feed-Kopfleiste (44er-Kreis wie der Plus-Knopf) mit Zähler.
struct ChatEntryButton: View {
    let onVideo: Bool
    @StateObject private var badge = ChatBadgeViewModel()

    var body: some View {
        NavigationLink {
            ChatListView()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(onVideo ? AppColor.onMedia : AppColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(onVideo ? Color.black.opacity(0.45) : AppColor.surfaceElevated)
                    .clipShape(Circle())
                if badge.count > 0 {
                    Text(badge.count > 9 ? "9+" : "\(badge.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(AppColor.heart)
                        .clipShape(Capsule())
                        .offset(x: 4, y: -2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Nachrichten")
        .onAppear { badge.start() }
    }
}

/// Übersicht: Chats und Chat-Anfragen.
struct ChatListView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @StateObject private var vm = ChatListViewModel()
    @State private var tab: Tab = .chats

    enum Tab: Hashable {
        case chats
        case requests
    }

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 8) {
                Picker("Bereich", selection: $tab) {
                    Text("Chats").tag(Tab.chats)
                    Text({ let n = vm.incoming.count + vm.groupInvites.count; return n == 0 ? "Anfragen" : "Anfragen (\(n))" }()).tag(Tab.requests)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if vm.isLoading {
                    ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = vm.loadError {
                    ErrorStateView(message: error)
                } else if tab == .chats {
                    chatsList
                } else {
                    requestsList
                }
            }
        }
        .navigationTitle("Nachrichten")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink { NewGroupView() } label: {
                    Image(systemName: "plus").foregroundColor(AppColor.accent)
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
        if vm.chats.isEmpty && vm.groups.isEmpty {
            EmptyStateView(
                message: "Noch keine Chats. Öffne ein Profil und tippe auf „Nachricht“, um jemandem zu schreiben.",
                systemImage: "bubble.left.and.bubble.right"
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(vm.groups) { group in
                        NavigationLink { GroupChatView(groupId: group.id) } label: {
                            GroupRow(group: group, myUid: vm.myUid)
                        }
                        .buttonStyle(RVPressStyle(scale: 0.98))
                    }
                    ForEach(vm.chats) { conversation in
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

    @ViewBuilder
    private var requestsList: some View {
        if vm.incoming.isEmpty && vm.outgoing.isEmpty && vm.groupInvites.isEmpty {
            EmptyStateView(message: "Keine Chat-Anfragen.", systemImage: "envelope.badge")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(vm.groupInvites) { group in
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
                    HStack(alignment: .top, spacing: RVSpacing.xs) {
                        // V3: Lesestatus der eigenen letzten Nachricht direkt in der Liste (aus vorhandenem readAt, keine Zusatzabfrage).
                        if conversation.isAccepted && conversation.lastMessageSenderUid == myUid && !marked {
                            ChatReadStatusIcon(status: ChatReadStatus.of(messageAt: conversation.lastMessageAtEpochMillis, otherReadAt: conversation.readAt[conversation.otherUid(myUid)]))
                                .padding(.top, 2)
                        }
                        Text(preview)
                            .font(unread ? .subheadline.weight(.semibold) : .subheadline)
                            .foregroundColor(marked ? .white : (unread ? AppColor.textPrimary : AppColor.textSecondary))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if unread {
                            Circle().fill(AppColor.accent).frame(width: 10, height: 10).padding(.top, 4)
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
            if messages.isEmpty {
                EmptyStateView(
                    message: "Schreib @\(vm.other.username) eine Nachricht. Die erste Nachricht wird als Chat-Anfrage gesendet – erst wenn sie angenommen wird, könnt ihr frei schreiben.",
                    systemImage: "bubble.left.and.bubble.right"
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            let times = messages.map(\.createdAtEpochMillis)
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
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                    }
                    .onAppear { scrollToBottom(proxy, messages) }
                    .onChange(of: messages.count) { _ in scrollToBottom(proxy, messages) }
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
                LocationShareButton(enabled: !vm.isSending, onLocation: { lat, lng in Task { await vm.sendLocation(lat: lat, lng: lng) } }, onError: { vm.errorToast = $0 }, onLive: { until in Task { _ = await vm.send(featureText("📍 Ich teile meinen Live-Standort bis ", "📍 I am sharing my live location until ") + Date(timeIntervalSince1970: until / 1000).formatted(date: .omitted, time: .shortened) + featureText(" (Freunde-Karte).", " (friends map).")) } })
                TextField(vm.conversation == nil ? "Chat-Anfrage schreiben …" : "Nachricht", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.subheadline)
                    .padding(.horizontal, RVSpacing.m + 2).padding(.vertical, 9)
                    .background(AppColor.surfaceElevated)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .onChange(of: draft) { value in
                        if value.count > ChatMessage.maxLength { draft = String(value.prefix(ChatMessage.maxLength)) }
                    }
                Button {
                    let text = draft
                    Task {
                        if await vm.send(text) {
                            draft = ""
                            RVHaptic.light()
                        }
                    }
                } label: {
                    ZStack {
                        if vm.isSending {
                            ProgressView().tint(AppColor.onBrand)
                        } else {
                            Image(systemName: "paperplane.fill").foregroundColor(AppColor.onBrand)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .background(AppColor.brandGradient)
                    .clipShape(Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isSending)
            }
            .padding(16)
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

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 60) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                if let photoId = message.photoId { ChatPhotoBubble(id:photoId,expiresAt:message.photoExpiresAt) }
                else if let location = message.location {
                    LocationShareBubble(lat: location.lat, lng: location.lng, label: featureText("In Karten öffnen", "Open in Maps"))
                } else {
                    Text(message.text)
                        .font(.body)
                        .foregroundColor(isMine ? AppColor.onBrand : AppColor.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(isMine ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.glass))
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                }
                HStack(spacing: RVSpacing.xs) {
                    Text(chatTimeLabel(message.createdAtEpochMillis))
                        .font(.caption2)
                        .foregroundColor(AppColor.textSecondary)
                    if let readStatus { ChatReadStatusIcon(status: readStatus) }
                }
                .padding(.horizontal, 6)
            }
            if !isMine { Spacer(minLength: 60) }
        }
    }
}
