import SwiftUI

struct CommentsSheet: View {
    let item: FeedItem
    let user: User
    @ObservedObject var vm: FeedViewModel
    let onAuthorTap: (String) -> Void

    @State private var draft = ""

    private var visibleComments: [Comment] {
        vm.comments.filter { !vm.blockedUids.contains($0.authorUid) && (!$0.isHiddenByModerator || $0.authorUid == user.uid || user.role == .admin) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Kommentare")
                .font(.headline)
                .foregroundColor(AppColor.onDark)
                .padding(.top, 18)
                .padding(.bottom, 10)

            if vm.commentsLoading {
                ProgressView().tint(AppColor.volt).frame(maxHeight: .infinity)
            } else if visibleComments.isEmpty {
                Text("Noch keine Kommentare. Sei der/die Erste!")
                    .font(.subheadline)
                    .foregroundColor(AppColor.onDarkMuted)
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
                    .padding(12)
                    .background(AppColor.surfaceDarkAlt)
                    .foregroundColor(AppColor.onDark)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Button {
                    let text = draft
                    draft = ""
                    Task { await vm.addComment(text, user: user) }
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundColor(AppColor.onBrand)
                        .frame(width: 46, height: 46)
                        .background(AppColor.brandGradient)
                        .clipShape(Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .background(AppColor.surfaceDark.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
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
                    .foregroundColor(AppColor.onDark)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if comment.authorUid != user.uid {
                Button { Task { await vm.reportComment(comment) } } label: {
                    Image(systemName: "exclamationmark.bubble")
                        .font(.system(size: 14))
                        .foregroundColor(AppColor.onDarkMuted)
                        .frame(width: 30, height: 30)
                }
            }
            if comment.authorUid == user.uid || user.role == .admin {
                Button {
                    Task { await vm.deleteComment(comment, user: user) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15))
                        .foregroundColor(AppColor.onDarkMuted)
                        .frame(width: 30, height: 30)
                }
            }
        }
    }
}
