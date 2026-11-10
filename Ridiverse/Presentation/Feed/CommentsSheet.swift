import SwiftUI

struct CommentsSheet: View {
    let item: FeedItem
    let user: User
    @ObservedObject var vm: FeedViewModel
    let onAuthorTap: (String) -> Void

    @State private var draft = ""
    /// Kommentar, für den gerade die Melde-Bestätigung offen ist. Ein Tipp auf das Symbol meldet
    /// nicht mehr sofort, sondern fragt erst nach.
    @State private var pendingReport: Comment?

    private var visibleComments: [Comment] {
        vm.comments.filter { !vm.blockedUids.contains($0.authorUid) && (!$0.isHiddenByModerator || $0.authorUid == user.uid || user.role == .admin) }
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
                            ReportedContent(key: (item.isVideo ? "shorts/" : "posts/") + item.id + "/comments/" + comment.id) { commentRow(comment) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }

            HStack(spacing: 10) {
                TextField("Kommentar schreiben …", text: $draft)
                    .font(.subheadline)
                    .padding(.horizontal, RVSpacing.m + 2).padding(.vertical, 9)
                    .background(AppColor.fieldGlass)
                    .foregroundColor(AppColor.textPrimary)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(AppColor.separator, lineWidth: 0.5))
                Button {
                    let text = draft
                    draft = ""
                    Task { await vm.addComment(text, user: user) }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(AppColor.onBrand)
                        .frame(width: 40, height: 40)
                        .background(AppColor.brandGradient)
                        .clipShape(Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .presentationDetents([.medium, .large])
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
                Text(comment.text)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
