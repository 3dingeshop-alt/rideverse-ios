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

    private var avatarSize: CGFloat { 50 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RVSpacing.m) {
                ZStack {
                    Circle().fill(AppColor.brandGradient)
                    Image(systemName: "person.3.fill").foregroundColor(AppColor.onBrand)
                }
                .frame(width: avatarSize, height: avatarSize)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(group.name).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        Spacer(minLength: RVSpacing.s)
                        Text(chatTimeLabel(group.sortKey)).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    HStack(alignment: .top) {
                        Text(preview)
                            .font(unread ? .subheadline.weight(.semibold) : .subheadline)
                            .foregroundColor(unread ? AppColor.textPrimary : AppColor.textSecondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if unread { Circle().fill(AppColor.accent).frame(width: RVSpacing.s + 2, height: RVSpacing.s + 2).padding(.top, RVSpacing.xs) }
                    }
                }
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
            .contentShape(Rectangle())
            RVDivider(inset: RVSpacing.l + avatarSize + RVSpacing.m)
        }
    }
}

/// Gruppen-Einladung in der Anfragen-Liste (Pendant zu GroupInviteRow in ChatScreens.kt).
struct GroupInviteCard: View {
    let group: ChatGroup
    @ObservedObject var vm: ChatListViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            NavigationLink { GroupChatView(groupId: group.id) } label: {
                HStack(spacing: RVSpacing.m) {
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
            .buttonStyle(RVPressStyle(scale: 0.98))
            HStack(spacing: RVSpacing.m) {
                RidiverseSecondaryButton(title: "Ablehnen", isDestructive: true) { Task { await vm.declineGroup(group) } }
                RidiversePrimaryButton(title: "Annehmen") { Task { await vm.acceptGroup(group) } }
            }
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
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
                    .padding(.horizontal, RVSpacing.m + 2).padding(.vertical, RVSpacing.s + 1)
                    .background(AppColor.surfaceElevated)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .padding(RVSpacing.l)
                    .onChange(of: name) { value in
                        if value.count > ChatGroup.maxNameLength { name = String(value.prefix(ChatGroup.maxNameLength)) }
                    }
                if vm.contacts.isEmpty {
                    EmptyStateView(
                        message: featureText("Du hast noch keine angenommenen Chats. Lade zuerst jemanden zum Chatten ein, bevor du eine Gruppe erstellst.", "You don't have any accepted chats yet. Invite someone to chat first before creating a group."),
                        systemImage: "person.badge.plus"
                    )
                } else {
                    selectionHeader
                    if vm.selectionIsFull { limitHint }
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(vm.contacts, id: \.uid) { contact in contactRow(contact) }
                        }
                    }
                }
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Gruppe erstellen", "Create group")), isLoading: vm.busy, isEnabled: !vm.contacts.isEmpty && !vm.selected.isEmpty) {
                    Task { await vm.create(name: name) }
                }
                .padding(RVSpacing.l)
            }
        }
        .navigationTitle(featureText("Neue Gruppe", "New group"))
        .navigationBarTitleDisplayMode(.inline)
        .toast($vm.error, isError: true)
        .sheet(isPresented: $vm.showUpsell) { PlusUpsellSheet(reason: .groupLimit(limit: vm.upsellLimit), gates: vm.gates) }
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
        .onChange(of: vm.createdGroupId) { id in createdGroupId = id }
        .background {
            NavigationLink(isActive: Binding(get: { createdGroupId != nil }, set: { if !$0 { createdGroupId = nil } })) {
                if let id = createdGroupId { GroupChatView(groupId: id) }
            } label: { EmptyView() }
        }
    }

    /// „Mitglieder auswählen“ mit Zähler (z. B. 3 / 7), sobald das Limit des Kontos bekannt ist.
    private var selectionHeader: some View {
        HStack {
            Text(featureText("Mitglieder auswählen", "Select members"))
            Spacer()
            if vm.gates?.ownGroupLimit != nil { Text("\(vm.selected.count) / \(vm.maxInvites)") }
        }
        .font(.footnote).foregroundColor(AppColor.textSecondary)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.xs + 2)
    }

    /// Hinweis, wenn die Auswahl das Limit erreicht hat; ohne Plus mit Weg zur Plus-Erklärung.
    private var limitHint: some View {
        HStack(spacing: RVSpacing.s) {
            Text(featureText("Mehr Personen passen für dich nicht in eine Gruppe.", "You can't add more people to a group."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, RVSpacing.l).padding(.bottom, RVSpacing.s)
    }

    private func contactRow(_ contact: ChatParticipant) -> some View {
        let checked = vm.selected.contains(contact.uid)
        let blocked = !checked && vm.selectionIsFull
        return VStack(spacing: 0) {
            Button { vm.toggle(contact.uid) } label: {
                HStack(spacing: RVSpacing.m) {
                    AuthorAvatar(avatarUrl: contact.avatarUrl, username: contact.username, size: 44)
                    UsernameLabel(username: contact.username, isVerified: contact.isVerified, uid: contact.uid)
                    Spacer()
                    ZStack {
                        Circle().fill(checked ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.surfaceElevated))
                        if checked { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundColor(AppColor.onBrand) }
                    }
                    .frame(width: 24, height: 24)
                }
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s + 2)
                .contentShape(Rectangle())
                .opacity(blocked ? 0.5 : 1)
            }
            .buttonStyle(.plain)
            .disabled(blocked)
            .accessibilityAddTraits(checked ? .isSelected : [])
            RVDivider(inset: RVSpacing.l + 44 + RVSpacing.m)
        }
    }
}

/// Ein Gruppenchat in Echtzeit – gleiche Nachrichtenbausteine wie ChatView (Pendant zu
/// GroupChatScreen in GroupChatScreens.kt).
struct GroupChatView: View {
    /// Im Chat- und KI-Bereich stört die Tab-Leiste (Eingabefeld unten): ausgeblendet, solange der Bildschirm offen ist.
    @StateObject private var hidesTabBar = TabBarHider()
    @StateObject private var vm: GroupChatViewModel
    @StateObject private var voice: GroupVoiceViewModel
    @ObservedObject private var rideCenter = GroupRideCenter.shared
    @State private var draft = ""
    @State private var deletingMessage: ChatMessage?
    @State private var showInfo = false
    @State private var gates: PlusGates?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.rvPageVisible) private var pageVisible

    /// Aus einem Funk-Anruf geöffnet: direkt beitreten.
    private let joinsVoice: Bool

    init(groupId: String, joinsVoice: Bool = false) {
        self.joinsVoice = joinsVoice
        _vm = StateObject(wrappedValue: GroupChatViewModel(groupId: groupId))
        _voice = StateObject(wrappedValue: GroupVoiceViewModel(groupId: groupId))
    }

    private var isMember: Bool { vm.group?.isMember(vm.myUid) == true }

    /// Aufbau getrennt vom Verhalten in `body`: kürzere Ausdrücke für den Swift-Typprüfer.
    private var chatPage: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 0) {
                if isMember {
                    GroupLivePanel(groupId: vm.groupId, groupName: vm.group?.name ?? "", voice: voice, lastMessage: vm.group?.lastMessageText ?? "") { vm.send($0) }
                }
                messageArea
                bottomBar
            }
        }
        .navigationTitle(vm.group?.name ?? featureText("Chat", "Chat"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { titleView }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showInfo = true } label: { Image(systemName: "info.circle").foregroundColor(AppColor.accent).frame(width: 40, height: 40).contentShape(Rectangle()) }
                    .accessibilityLabel(featureText("Gruppeninfo", "Group info"))
            }
        }
        .sheet(isPresented: $showInfo) {
            if let group = vm.group {
                GroupInfoView(group: group, myUid: vm.myUid, gates: gates) { Task { await vm.leaveGroup() } }
            }
        }
    }

    var body: some View {
        chatPage
        .toast($vm.errorToast, isError: true)
        .toast($vm.reportToast)
        .toast($voice.toast, isError: true)
        .toast($rideCenter.notice, isError: true)
        .task { await vm.start() }
        .task(id: isMember) {
            guard isMember else { return }
            await voice.load()
            if joinsVoice { await voice.join(groupName: vm.group?.name ?? "") }
            gates = try? await PlusGatesRepository.shared.gates()
        }
        .onAppear { GroupChatPresence.shared.opened(vm.groupId) }
        .onChange(of: pageVisible) { visible in
            if visible { GroupChatPresence.shared.opened(vm.groupId) } else { GroupChatPresence.shared.closed(vm.groupId) }
        }
        // Funk und Gruppenfahrt laufen bei ausgeschaltetem Bildschirm und außerhalb des Chats weiter (`GroupActivityBanner`).
        .onDisappear {
            vm.stop()
            GroupChatPresence.shared.closed(vm.groupId)
        }
        .onChange(of: voice.session.endReason) { reason in
            // Liegt die Karte der Fahrt darüber, zeigt sie den Hinweis.
            if reason != nil && !rideCenter.mapVisible { voice.noteEnd() }
        }
        .onChange(of: vm.left) { left in
            if left {
                Task { await voice.leaveIfActive() }
                if rideCenter.groupId == vm.groupId { rideCenter.leave() }
                dismiss()
            }
        }
    }

    /// Kopfzeile wie bei WhatsApp: Gruppenname mit Mitgliederzahl, Tippen öffnet die Gruppeninfo.
    private var titleView: some View {
        Button { showInfo = true } label: {
            VStack(spacing: 0) {
                Text(vm.group?.name ?? featureText("Chat", "Chat"))
                    .font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                if let count = vm.group?.members.count {
                    Text(featureText("\(count) Mitglieder", "\(count) members"))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(vm.group == nil)
    }

    @ViewBuilder
    private var messageArea: some View {
        if let messages = vm.messages {
            if messages.isEmpty && vm.outbox.isEmpty {
                EmptyStateView(message: featureText("Noch keine Nachrichten.", "No messages yet."), systemImage: "bubble.left.and.bubble.right")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            let times = messages.map(\.createdAtEpochMillis)
                            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                                // V3 (wie WhatsApp): Datums-Trenner und Name nur über der ersten Nachricht einer Folge derselben Person.
                                let newDay = ChatDay.startsNewDay(times, at: index)
                                let continues = !newDay && index > 0 && messages[index - 1].senderUid == message.senderUid
                                if newDay { ChatDaySeparator(millis: message.createdAtEpochMillis) }
                                ReportedContent(key: "groups/\(vm.groupId)/messages/\(message.id)") {
                                    VStack(alignment: .leading, spacing: 2) {
                                    if message.senderUid != vm.myUid && !continues {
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
                            ForEach(vm.waiting) { item in
                                ChatOutgoingBubble(item: item, retry: { vm.enqueue(item) }, discard: { vm.discard(item) })
                                    .id(item.id)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 12)
                    }
                    .onAppear { scrollToBottom(proxy, messages) }
                    .onChange(of: messages.count) { _ in scrollToBottom(proxy, messages) }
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
                LocationShareButton(enabled: true, onLocation: { lat, lng in Task { await vm.sendLocation(lat: lat, lng: lng) } }, onError: { vm.errorToast = $0 }, onLive: { until in Task { @MainActor in vm.send(featureText("📍 Ich teile meinen Live-Standort bis ", "📍 I am sharing my live location until ") + Date(timeIntervalSince1970: until / 1000).formatted(date: .omitted, time: .shortened) + featureText(" (Freunde-Karte).", " (friends map).")) } })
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
                    if vm.send(draft) {
                        draft = ""
                        RVHaptic.light()
                    }
                } label: {
                    ZStack {
                        Image(systemName: "paperplane.fill").foregroundColor(AppColor.onBrand)
                    }
                    .frame(width: 40, height: 40)
                    .background(AppColor.brandGradient)
                    .clipShape(Circle())
                    .contentShape(Rectangle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
    }
}
