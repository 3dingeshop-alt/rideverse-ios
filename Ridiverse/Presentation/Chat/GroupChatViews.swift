import SwiftUI

/// Gruppenchat-Zeile in der Chats-Liste (Pendant zu GroupRow in ChatScreens.kt).
struct GroupRow: View {
    let group: ChatGroup
    let myUid: String

    private var unread: Bool { group.isUnread(for: myUid) }
    private var preview: String {
        if group.lastMessageSenderUid.isEmpty { return featureText("\(group.members.count) Mitglieder", "\(group.members.count) members") }
        if group.lastMessageSenderUid == myUid { return featureText("Du: \(group.lastMessageText)", "You: \(group.lastMessageText)") }
        return group.lastMessageText
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppColor.brandGradient)
                    Image(systemName: "person.3.fill").foregroundColor(AppColor.onBrand)
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(group.name).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(chatTimeLabel(group.sortKey)).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    HStack(alignment: .top) {
                        Text(preview)
                            .font(unread ? .subheadline.weight(.semibold) : .subheadline)
                            .foregroundColor(unread ? AppColor.textPrimary : AppColor.textSecondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if unread { Circle().fill(AppColor.accent).frame(width: 10, height: 10).padding(.top, 4) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .contentShape(Rectangle())
            Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, 78)
        }
    }
}

/// Gruppen-Einladung in der Anfragen-Liste (Pendant zu GroupInviteRow in ChatScreens.kt).
struct GroupInviteCard: View {
    let group: ChatGroup
    @ObservedObject var vm: ChatListViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink { GroupChatView(groupId: group.id) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(AppColor.brandGradient)
                        Image(systemName: "person.3.fill").foregroundColor(AppColor.onBrand)
                    }
                    .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).font(.headline).foregroundColor(AppColor.textPrimary)
                        Text(String(format: NSLocalizedString("chat_group_invite_wants", comment: "Group invite"), group.name))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                    Spacer(minLength: 6)
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                RidiverseSecondaryButton(title: "Ablehnen", isDestructive: true) { Task { await vm.declineGroup(group) } }
                RidiversePrimaryButton(title: "Annehmen") { Task { await vm.acceptGroup(group) } }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(AppColor.separator).frame(height: 0.5) }
    }
}

/// Neue Gruppe: Name + Auswahl bereits angenommener 1:1-Kontakte (Pendant zu NewGroupScreen in
/// GroupChatScreens.kt). Jede ausgewählte Person wird eingeladen und muss selbst zustimmen.
struct NewGroupView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @StateObject private var vm = GroupCreateViewModel()
    @State private var name = ""
    @State private var createdGroupId: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 0) {
                TextField(featureText("Gruppenname", "Group name"), text: $name)
                    .font(.subheadline)
                    .padding(.horizontal, RVSpacing.m + 2).padding(.vertical, 9)
                    .background(AppColor.surfaceElevated)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(16)
                    .onChange(of: name) { value in
                        if value.count > ChatGroup.maxNameLength { name = String(value.prefix(ChatGroup.maxNameLength)) }
                    }
                if vm.contacts.isEmpty {
                    EmptyStateView(
                        message: featureText("Du hast noch keine angenommenen Chats. Lade zuerst jemanden zum Chatten ein, bevor du eine Gruppe erstellst.", "You don't have any accepted chats yet. Invite someone to chat first before creating a group."),
                        systemImage: "person.badge.plus"
                    )
                } else {
                    Text(featureText("Mitglieder auswählen", "Select members"))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(vm.contacts, id: \.uid) { contact in
                                let checked = vm.selected.contains(contact.uid)
                                Button { vm.toggle(contact.uid) } label: {
                                    HStack(spacing: 12) {
                                        AuthorAvatar(avatarUrl: contact.avatarUrl, username: contact.username, size: 44)
                                        UsernameLabel(username: contact.username, isVerified: contact.isVerified, uid: contact.uid)
                                        Spacer()
                                        ZStack {
                                            Circle().fill(checked ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceElevated))
                                            if checked { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundColor(AppColor.onBrand) }
                                        }
                                        .frame(width: 24, height: 24)
                                    }
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Rectangle().fill(AppColor.separator).frame(height: 0.5).padding(.leading, 72)
                            }
                        }
                    }
                }
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Gruppe erstellen", "Create group")), isLoading: vm.busy, isEnabled: !vm.contacts.isEmpty) {
                    Task { await vm.create(name: name) }
                }
                .padding(16)
            }
        }
        .navigationTitle(featureText("Neue Gruppe", "New group"))
        .navigationBarTitleDisplayMode(.inline)
        .toast($vm.error, isError: true)
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
        .onChange(of: vm.createdGroupId) { id in createdGroupId = id }
        .background {
            NavigationLink(isActive: Binding(get: { createdGroupId != nil }, set: { if !$0 { createdGroupId = nil } })) {
                if let id = createdGroupId { GroupChatView(groupId: id) }
            } label: { EmptyView() }
        }
    }
}

/// Ein Gruppenchat in Echtzeit – gleiche Nachrichtenbausteine wie ChatView (Pendant zu
/// GroupChatScreen in GroupChatScreens.kt).
struct GroupChatView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @StateObject private var vm: GroupChatViewModel
    @State private var draft = ""
    @State private var deletingMessage: ChatMessage?
    @State private var showLeaveConfirm = false
    @Environment(\.dismiss) private var dismiss

    init(groupId: String) { _vm = StateObject(wrappedValue: GroupChatViewModel(groupId: groupId)) }

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 0) {
                messageArea
                bottomBar
            }
        }
        .navigationTitle(vm.group?.name ?? featureText("Chat", "Chat"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showLeaveConfirm = true } label: { Image(systemName: "rectangle.portrait.and.arrow.right").foregroundColor(AppColor.accent) }
            }
        }
        .confirmationDialog(featureText("Gruppe wirklich verlassen?", "Leave this group?"), isPresented: $showLeaveConfirm, titleVisibility: .visible) {
            Button(featureText("Gruppe verlassen", "Leave group"), role: .destructive) { Task { await vm.leaveGroup() } }
        }
        .toast($vm.errorToast, isError: true)
        .toast($vm.reportToast)
        .task { await vm.start() }
        .onDisappear { vm.stop() }
        .onChange(of: vm.left) { left in if left { dismiss() } }
    }

    @ViewBuilder
    private var messageArea: some View {
        if let messages = vm.messages {
            if messages.isEmpty {
                EmptyStateView(message: featureText("Noch keine Nachrichten.", "No messages yet."), systemImage: "bubble.left.and.bubble.right")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(messages) { message in
                                ReportedContent(key: "groups/\(vm.groupId)/messages/\(message.id)") {
                                    VStack(alignment: .leading, spacing: 2) {
                                    if message.senderUid != vm.myUid {
                                        UsernameLabel(username: vm.group?.memberInfo[message.senderUid]?.username ?? featureText("Nutzer", "User"), isVerified: false, font: .caption2.weight(.semibold), prefix: "", uid: message.senderUid)
                                            .padding(.horizontal, 6)
                                    }
                                    MessageBubble(message: message, isMine: message.senderUid == vm.myUid)
                                        .confirmationDialog(featureText("Nachricht für beide löschen?", "Delete message for both?"), isPresented: Binding(get: { deletingMessage?.id == message.id }, set: { if !$0 { deletingMessage = nil } }), titleVisibility: .visible) {
                                            Button(featureText("Löschen", "Delete"), role: .destructive) { deletingMessage = nil; Task { await vm.deleteMessage(message) } }
                                            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { deletingMessage = nil }
                                        }
                                        .contextMenu {
                                            if message.senderUid == vm.myUid {
                                                Button(role: .destructive) { deletingMessage = message } label: { Label(featureText("Für beide löschen", "Delete for both"), systemImage: "trash") }
                                            } else {
                                                Button { Task { await vm.reportMessage(message) } } label: { Label(featureText("Nachricht melden", "Report message"), systemImage: "flag") }
                                            }
                                        }
                                    }
                                }
                                .id(message.id)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 12)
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
        if let group = vm.group, group.isInvited(me) {
            VStack(spacing: 10) {
                Text(String(format: NSLocalizedString("chat_request_decision_bar_text", comment: "Group invite notice"), group.name))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    RidiverseSecondaryButton(title: "Ablehnen", isDestructive: true) { Task { await vm.decline() } }
                    RidiversePrimaryButton(title: "Annehmen") { Task { await vm.accept() } }
                }
            }
            .padding(16)
            .background(AppColor.glassTint)
        } else if let group = vm.group, group.isMember(me) {
            HStack(spacing: 10) {
                LocationShareButton(enabled: !vm.isSending, onLocation: { lat, lng in Task { await vm.sendLocation(lat: lat, lng: lng) } }, onError: { vm.errorToast = $0 }, onLive: { until in Task { _ = await vm.send(featureText("📍 Ich teile meinen Live-Standort bis ", "📍 I am sharing my live location until ") + Date(timeIntervalSince1970: until / 1000).formatted(date: .omitted, time: .shortened) + featureText(" (Freunde-Karte).", " (friends map).")) } })
                TextField(featureText("Nachricht", "Message"), text: $draft, axis: .vertical)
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
                    Task { if await vm.send(text) { draft = "" } }
                } label: {
                    ZStack {
                        if vm.isSending { ProgressView().tint(AppColor.onBrand) }
                        else { Image(systemName: "paperplane.fill").foregroundColor(AppColor.onBrand) }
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
}
