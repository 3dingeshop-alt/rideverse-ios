import SwiftUI

struct CommentsSheet: View {
    let item: FeedItem
    let user: User
    @ObservedObject var vm: FeedViewModel
    let onAuthorTap: (String) -> Void

    @State private var draft = ""
    @State private var showStickers = false
    @State private var isSending=false
    @State private var sendError:String?
    @State private var pendingSticker:CommentSticker?
    @State private var clientRequestId=UUID().uuidString
    @State private var detent:PresentationDetent = .medium
    /// Kommentar, für den gerade die Melde-Bestätigung offen ist. Ein Tipp auf das Symbol meldet
    /// nicht mehr sofort, sondern fragt erst nach.
    @State private var pendingReport: Comment?
    /// Kommentar, auf den gerade geantwortet wird.
    @State private var replyTo: Comment?

    private var visibleComments: [Comment] {
        let shown = vm.comments.filter { !vm.blockedUids.contains($0.authorUid) && (!$0.isHiddenByModerator || $0.authorUid == user.uid || user.role == .admin) }
        // Hauptkommentare in Reihenfolge, Antworten direkt darunter; verwaiste Antworten bleiben sichtbar.
        let ids = Set(shown.map { $0.id })
        let roots = shown.filter { $0.parentCommentId == nil || !ids.contains($0.parentCommentId ?? "") }
        return roots.flatMap { root in
            [root] + shown.filter { $0.parentCommentId == root.id }.sorted { $0.createdAtEpochMillis < $1.createdAtEpochMillis }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Kommentare")
                .font(.headline)
                .foregroundColor(AppColor.textPrimary)
                .padding(.top, 18)
                .padding(.bottom, 10)

            if vm.commentsLoading {
                ProgressView().tint(AppColor.accent).frame(maxHeight: .infinity)
            } else if visibleComments.isEmpty {
                Text("Noch keine Kommentare. Sei der/die Erste!")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textSecondary)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(visibleComments) { comment in
                            ReportedContent(key: (item.isVideo ? "shorts/" : "posts/") + item.id + "/comments/" + comment.id) { commentRow(comment).padding(.leading, comment.parentCommentId == nil ? 0 : 44) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }

            if let target = replyTo {
                HStack {
                    Text(featureText("Antwort an ", "Replying to ") + target.authorUsername).font(.footnote).foregroundColor(AppColor.textSecondary)
                    Spacer()
                    Button { replyTo = nil } label: { Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.textSecondary) }.disabled(isSending)
                }
                .padding(.horizontal, 16)
            }
            HStack {
                Button("Sticker") { showStickers.toggle() }.font(.footnote).foregroundColor(AppColor.accent).disabled(isSending)
                Spacer()
            }.padding(.horizontal, RVSpacing.l)
            if showStickers {
                CommentStickerPicker { sticker in
                    guard !isSending else{return}
                    pendingSticker=sticker;clientRequestId=UUID().uuidString
                    Task {await submit()}
                }.disabled(isSending)
            }
            if isSending {
                HStack {ProgressView().tint(AppColor.accent);Text(featureText("Wird gesendet …","Sending …")).font(.footnote)}.padding(RVSpacing.s)
            }
            if let sendError {
                VStack(alignment:.leading,spacing:RVSpacing.s){
                    Text(sendError).font(.footnote).foregroundColor(AppColor.error)
                    HStack {
                        Button(featureText("Erneut senden","Retry send")){Task{await submit()}}
                        Button(featureText("Abbrechen","Cancel")){self.sendError=nil;pendingSticker=nil;clientRequestId=UUID().uuidString}
                    }.disabled(isSending)
                }.padding(.horizontal,RVSpacing.l)
            }
            MentionSuggestions(text: $draft).padding(.horizontal, RVSpacing.l)
            HStack(spacing: 10) {
                TextField("Kommentar schreiben …", text: $draft)
                    .disabled(isSending)
                    .font(.subheadline)
                    .padding(.horizontal, RVSpacing.m + 2).padding(.vertical, 9)
                    .background(AppColor.fieldGlass)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(AppColor.separator, lineWidth: 0.5))
                Button {
                    pendingSticker=nil;clientRequestId=UUID().uuidString
                    Task {await submit()}
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(AppColor.onBrand)
                        .frame(width: 40, height: 40)
                        .background(AppColor.brandGradient)
                        .clipShape(Circle())
                }
                .disabled(isSending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .presentationDetents([.medium, .large],selection:$detent)
        .interactiveDismissDisabled(isSending)
        .onChange(of:showStickers){open in if open {detent = .large}}
        .rideverseAppearance()
        .rvGlassSheet()
        .confirmationDialog(
            String(localized: "feed_report_comment_title"),
            isPresented: Binding(get: { pendingReport != nil }, set: { if !$0 { pendingReport = nil } }),
            titleVisibility: .visible,
            presenting: pendingReport
        ) { comment in
            Button(String(localized: "feed_report_action"), role: .destructive) {
                pendingReport = nil
                Task { await vm.reportComment(comment) }
            }
            Button(String(localized: "common_cancel"), role: .cancel) { pendingReport = nil }
        } message: { _ in
            Text(String(localized: "feed_report_comment_message"))
        }
    }

    @MainActor private func submit() async {
        guard !isSending,pendingSticker != nil || !draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        isSending=true;sendError=nil
        let sticker=pendingSticker,target=replyTo,requestId=clientRequestId,text=draft
        defer{isSending=false}
        do {
            try await vm.sendComment(item:item,text:sticker?.title ?? text,user:user,replyTo:target,stickerId:sticker?.id,clientRequestId:sticker == nil ? nil:requestId)
            if sticker == nil {draft=""}
            pendingSticker=nil;replyTo=nil;showStickers=false;clientRequestId=UUID().uuidString
        }catch{sendError=error.stickerErrorMessage}
    }

    private func commentRow(_ comment: Comment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                onAuthorTap(comment.authorUid)
            } label: {
                AuthorAvatar(avatarUrl: comment.authorAvatarUrl, username: comment.authorUsername, size: 34)
            }
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    onAuthorTap(comment.authorUid)
                } label: {
                    UsernameLabel(username: comment.authorUsername, isVerified: comment.authorIsVerified, font: .subheadline.weight(.bold), prefix: "",uid: comment.authorUid)
                }
                if let sticker = CommentSticker.fromId(comment.stickerId) {
                    CommentStickerCard(sticker: sticker)
                } else { Text(comment.text)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button { replyTo = comment } label: {
                    Text(featureText("Antworten", "Reply")).font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
            if comment.authorUid != user.uid {
                Button { pendingReport = comment } label: {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.system(size: 14))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(width: 30, height: 30)
                }
            }
            if comment.authorUid == user.uid || user.role == .admin {
                Button {
                    Task { await vm.deleteComment(comment, user: user) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(width: 30, height: 30)
                }
            }
        }
    }
}
