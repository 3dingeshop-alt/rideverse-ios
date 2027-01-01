import SwiftUI

/// Kommentare: Senden, Liken und Löschen wirken sofort (`CommentThread`), das Blatt wartet nie auf den Server.
struct CommentsSheet: View {
    let item: FeedItem
    let user: User
    @ObservedObject var vm: FeedViewModel
    let onAuthorTap: (String) -> Void
    @ObservedObject private var thread: CommentThread

    @State private var draft = ""
    @State private var showStickers = false
    @State private var detent: PresentationDetent = .medium
    /// Kommentar, auf den gerade geantwortet wird.
    @State private var replyTo: Comment?
    /// Hauptkommentare, deren weitere Antworten aufgeklappt sind.
    @State private var expanded = Set<String>()
    @FocusState private var writing: Bool
    private static let reactions = ["🔥", "😂", "😍", "🤯", "👏", "🏍️", "🛴"]
    private static let visibleReplies = 2

    init(item: FeedItem, user: User, vm: FeedViewModel, onAuthorTap: @escaping (String) -> Void) {
        self.item = item
        self.user = user
        self.vm = vm
        self.onAuthorTap = onAuthorTap
        _thread = ObservedObject(wrappedValue: vm.thread(for: item))
    }

    private var shown: [Comment] {
        thread.comments.filter { !vm.blockedUids.contains($0.authorUid) && (!$0.isHiddenByModerator || $0.authorUid == user.uid || user.role == .admin) }
    }
    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let visible = shown
        VStack(spacing: 0) {
            header(count: visible.count)
            RVDivider(inset: 0)
            list(visible)
            composer
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: showStickers) { open in if open { detent = .large; writing = false } }
        .onChange(of: writing) { active in if active { showStickers = false } }
        .task { await thread.load() }
        .toast($thread.toast)
        .toast($thread.errorToast, isError: true)
        .rideverseAppearance()
        .rvGlassSheet()
    }

    // MARK: - Kopf

    private func header(count: Int) -> some View {
        HStack(spacing: RVSpacing.s) {
            Text("Kommentare").font(.headline).foregroundColor(AppColor.textPrimary)
            if count > 0 { RollingCount(value: count).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary) }
            Spacer(minLength: RVSpacing.s)
            if count > 1 {
                HStack(spacing: RVSpacing.xs) {
                    ForEach(CommentSort.allCases) { value in
                        Button { withAnimation(RVMotion.settle) { thread.select(value) } } label: {
                            Text(value.title)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(thread.sort == value ? AppColor.onBrand : AppColor.textSecondary)
                                .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s - 2)
                                .background(thread.sort == value ? AppColor.pulse : Color.clear, in: Capsule())
                        }
                        .buttonStyle(RVPressStyle(scale: 0.94))
                        .accessibilityAddTraits(thread.sort == value ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(2)
                .background(AppColor.fieldGlass, in: Capsule())
            }
        }
        .frame(minHeight: 32)
        .padding(.horizontal, RVSpacing.l)
        .padding(.top, RVSpacing.xl)
        .padding(.bottom, RVSpacing.m)
    }

    // MARK: - Liste

    @ViewBuilder private func list(_ visible: [Comment]) -> some View {
        if visible.isEmpty {
            Group {
                if thread.isLoading {
                    CommentSkeleton()
                } else if thread.loadFailed {
                    ErrorStateView(message: featureText("Kommentare konnten nicht geladen werden.", "Could not load comments.")) { Task { await thread.load() } }
                } else {
                    EmptyStateView(message: featureText("Noch keine Kommentare. Mach den Anfang!", "No comments yet. Start the conversation!"), systemImage: "bubble.left.and.bubble.right")
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: RVSpacing.l) {
                        ForEach(thread.roots(visible)) { root in
                            threadBlock(root, replies: visible.filter { $0.parentCommentId == root.id }.sorted { $0.createdAtEpochMillis < $1.createdAtEpochMillis })
                        }
                    }
                    .padding(.horizontal, RVSpacing.l)
                    .padding(.vertical, RVSpacing.m)
                    .animation(RVMotion.settle, value: visible.map(\.id))
                }
                .scrollDismissesKeyboard(.interactively)
                .opensMentionedProfiles()
                // Der eigene neue Kommentar steht oben (Antworten unter ihrem Kommentar) und soll gleich zu sehen sein.
                .onChange(of: thread.comments.count) { _ in
                    guard let last = thread.comments.last, last.delivery == .sending else { return }
                    if let parent = last.parentCommentId { expanded.insert(parent) }
                    let target = last.id
                    DispatchQueue.main.async { withAnimation(RVMotion.settle) { proxy.scrollTo(target, anchor: .center) } }
                }
            }
        }
    }

    private func threadBlock(_ root: Comment, replies: [Comment]) -> some View {
        let open = expanded.contains(root.id) || replies.count <= Self.visibleReplies
        let visible = open ? replies : Array(replies.prefix(1))
        return VStack(alignment: .leading, spacing: RVSpacing.m) {
            row(root)
            ForEach(visible) { reply in row(reply).padding(.leading, 44) }
            if replies.count > Self.visibleReplies {
                Button {
                    withAnimation(RVMotion.settle) { if open { expanded.remove(root.id) } else { expanded.insert(root.id) } }
                } label: {
                    HStack(spacing: RVSpacing.s) {
                        Rectangle().fill(AppColor.separator).frame(width: RVSpacing.xxl, height: 1)
                        Text(open ? featureText("Antworten ausblenden", "Hide replies")
                                  : featureText("\(replies.count - 1) weitere Antworten", "\(replies.count - 1) more replies"))
                        Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 44)
            }
        }
    }

    private func row(_ comment: Comment) -> some View {
        ReportedContent(key: thread.reportKey(comment)) {
            CommentRow(comment: comment, user: user, thread: thread, onAuthorTap: onAuthorTap) {
                replyTo = comment
                writing = true
            }
        }
        .id(comment.id)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Eingabe

    private var composer: some View {
        VStack(spacing: RVSpacing.s) {
            if let target = replyTo {
                HStack {
                    Image(systemName: "arrowshape.turn.up.left.fill").font(.caption)
                    Text(featureText("Antwort an ", "Replying to ") + target.authorUsername).font(.footnote).lineLimit(1)
                    Spacer()
                    Button { replyTo = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(featureText("Antwort abbrechen", "Cancel reply"))
                }
                .foregroundColor(AppColor.textSecondary)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if showStickers {
                CommentStickerPicker { sticker in submit(sticker) }
            } else {
                HStack(spacing: 0) {
                    ForEach(Self.reactions, id: \.self) { reaction in
                        Button { draft += reaction } label: { Text(reaction).font(.title3).frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle()) }
                            .buttonStyle(RVPressStyle(scale: 0.8))
                    }
                }
            }
            MentionSuggestions(text: $draft)
            HStack(alignment: .bottom, spacing: RVSpacing.s) {
                AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 36)
                HStack(alignment: .bottom, spacing: RVSpacing.s) {
                    TextField(featureText("Kommentar schreiben …", "Write a comment …"), text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($writing)
                        .font(.subheadline)
                        .foregroundColor(AppColor.textPrimary)
                    Button { withAnimation(RVMotion.settle) { showStickers.toggle() } } label: {
                        Image(systemName: showStickers ? "keyboard" : "face.smiling")
                            .font(.body)
                            .foregroundColor(showStickers ? AppColor.accent : AppColor.textSecondary)
                    }
                    .accessibilityLabel("Sticker")
                }
                .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                .frame(minHeight: 36)
                .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                if canSend {
                    Button { submit(nil) } label: {
                        Image(systemName: "arrow.up")
                            .font(.headline)
                            .foregroundColor(AppColor.onBrand)
                            .frame(width: 36, height: 36)
                            .background(AppColor.pulse, in: Circle())
                    }
                    .buttonStyle(RVPressStyle(scale: 0.88))
                    .accessibilityLabel(featureText("Senden", "Send"))
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(RVMotion.press, value: canSend)
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m)
        .background(AppColor.surface.opacity(0.6))
        .overlay(alignment: .top) { RVDivider(inset: 0) }
        .animation(RVMotion.settle, value: replyTo?.id)
    }

    private func submit(_ sticker: CommentSticker?) {
        guard sticker != nil || canSend else { return }
        thread.send(text: draft, sticker: sticker, replyTo: replyTo, author: user)
        if sticker == nil { draft = "" }
        replyTo = nil
        showStickers = false
    }
}

/// Eine Kommentarzeile: Herz rechts, Doppeltipp likt ebenfalls, langes Drücken öffnet das Menü.
private struct CommentRow: View {
    let comment: Comment
    let user: User
    @ObservedObject var thread: CommentThread
    let onAuthorTap: (String) -> Void
    let onReply: () -> Void

    private var isOwn: Bool { comment.authorUid == user.uid }
    private var liked: Bool { thread.isLiked(comment, uid: user.uid) }
    private var count: Int { thread.likeCount(comment, uid: user.uid) }

    var body: some View {
        HStack(alignment: .top, spacing: RVSpacing.m - 2) {
            Button { onAuthorTap(comment.authorUid) } label: {
                AuthorAvatar(avatarUrl: comment.authorAvatarUrl, username: comment.authorUsername, size: comment.parentCommentId == nil ? 34 : 26)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                HStack(spacing: RVSpacing.s - 2) {
                    Button { onAuthorTap(comment.authorUid) } label: {
                        UsernameLabel(username: comment.authorUsername, isVerified: comment.authorIsVerified, font: .footnote.weight(.bold), color: AppColor.textSecondary, prefix: "", uid: comment.authorUid)
                    }
                    .buttonStyle(.plain)
                    if comment.authorUid == thread.item.authorUid {
                        Text(featureText("Ersteller", "Creator")).font(.caption2.weight(.bold)).foregroundColor(AppColor.accent)
                            .padding(.horizontal, RVSpacing.s - 2).padding(.vertical, 1)
                            .background(AppColor.accentSoft, in: Capsule())
                            .fixedSize()
                    }
                }
                content
                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if comment.delivery == .sent { likeButton }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if !liked { thread.toggleLike(comment, uid: user.uid) } }
        .opacity(comment.delivery == .sending ? 0.6 : 1)
        .animation(RVMotion.fade, value: comment.delivery)
        .contextMenu { if comment.delivery == .sent { menuItems } }
    }

    @ViewBuilder private var content: some View {
        if let sticker = CommentSticker.fromId(comment.stickerId) {
            CommentStickerCard(sticker: sticker)
        } else {
            Text(MentionLinker.attributed(comment.text))
                .font(.subheadline)
                .foregroundColor(AppColor.textPrimary)
                .tint(AppColor.accent)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var footer: some View {
        switch comment.delivery {
        case .sending:
            Label(featureText("Wird gesendet …", "Sending …"), systemImage: "clock").font(.caption).foregroundColor(AppColor.textSecondary)
        case .failed:
            HStack(spacing: RVSpacing.l) {
                Button { thread.retry(comment) } label: {
                    Label(featureText("Nicht gesendet – erneut senden", "Not sent – retry"), systemImage: "arrow.clockwise").foregroundColor(AppColor.error)
                }
                Button(featureText("Verwerfen", "Discard")) { thread.discard(comment) }.foregroundColor(AppColor.textSecondary)
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
        case .sent:
            HStack(spacing: RVSpacing.l) {
                Text(comment.shortAge)
                Button(featureText("Antworten", "Reply"), action: onReply).font(.caption.weight(.semibold)).buttonStyle(.plain)
                Menu { menuItems } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 20).contentShape(Rectangle())
                }
                .accessibilityLabel(featureText("Mehr", "More"))
                if thread.isLikedByCreator(comment, uid: user.uid) {
                    creatorLike.transition(.scale.combined(with: .opacity))
                }
            }
            .font(.caption)
            .foregroundColor(AppColor.textSecondary)
        }
    }

    /// Wie bei TikTok: kleines Profilbild des Erstellers mit Herz.
    private var creatorLike: some View {
        AuthorAvatar(avatarUrl: thread.item.authorAvatarUrl, username: thread.item.authorUsername, size: 18)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(AppColor.heart)
                    .shadow(color: AppColor.surface, radius: 1)
                    .offset(x: 5, y: 2)
            }
            .padding(.trailing, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(featureText("Gefällt dem Ersteller", "Liked by the creator"))
    }

    private var likeButton: some View {
        Button { thread.toggleLike(comment, uid: user.uid) } label: {
            VStack(spacing: 2) {
                LikeHeart(liked: liked, size: 17)
                // Der Platz bleibt frei, damit die Zeile beim ersten Like nicht springt.
                RollingCount(value: count).font(.caption2).foregroundColor(liked ? AppColor.heart : AppColor.textSecondary).opacity(count > 0 ? 1 : 0)
            }
            .frame(minWidth: 36, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? featureText("Gefällt mir nicht mehr", "Unlike") : featureText("Gefällt mir", "Like"))
        .accessibilityValue("\(count)")
    }

    @ViewBuilder private var menuItems: some View {
        Button(action: onReply) { Label(featureText("Antworten", "Reply"), systemImage: "arrowshape.turn.up.left") }
        if comment.stickerId == nil {
            Button { UIPasteboard.general.string = comment.text } label: { Label(featureText("Kopieren", "Copy"), systemImage: "doc.on.doc") }
        }
        if !isOwn {
            Button(role: .destructive) { Task { await thread.report(comment) } } label: { Label(featureText("Melden", "Report"), systemImage: "exclamationmark.bubble") }
        }
        if isOwn || user.role == .admin {
            Button(role: .destructive) { thread.delete(comment, user: user) } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
        }
    }
}

private extension Comment {
    /// Alter wie „5 Min.“ oder „2 Tg.“; ganz neue Kommentare zeigen „jetzt“.
    var shortAge: String {
        let seconds = max(0, Double(Int64.nowMillis - createdAtEpochMillis) / 1000)
        guard seconds >= 60 else { return featureText("jetzt", "now") }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return featureText("\(minutes) Min.", "\(minutes)m") }
        if minutes < 1_440 { return featureText("\(minutes / 60) Std.", "\(minutes / 60)h") }
        if minutes < 10_080 { return featureText("\(minutes / 1_440) Tg.", "\(minutes / 1_440)d") }
        return Date(timeIntervalSince1970: Double(createdAtEpochMillis) / 1000).formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: rvLocale))
    }
}

/// Platzhalter in Form von Kommentaren statt eines einzelnen Ladekreises.
private struct CommentSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.xl) {
            ForEach(0..<4, id: \.self) { index in
                HStack(alignment: .top, spacing: RVSpacing.m) {
                    Circle().fill(AppColor.surfaceRaised).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: RVSpacing.s) {
                        Capsule().fill(AppColor.surfaceRaised).frame(width: 90, height: 9)
                        Capsule().fill(AppColor.surfaceRaised).frame(width: index % 2 == 0 ? 220 : 160, height: 11)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(dimmed ? 0.45 : 1)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
        }
        .accessibilityLabel(featureText("Kommentare werden geladen", "Loading comments"))
    }
}
