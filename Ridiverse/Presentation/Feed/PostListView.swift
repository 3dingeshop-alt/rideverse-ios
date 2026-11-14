import SwiftUI

/// Beitragsliste für den "Feed"-Tab (Text-/Bild-Posts, z.B. für Treffen). [topInset] schiebt den
/// ersten Beitrag unter die Kopfleiste, damit er nicht verdeckt wird.
struct PostListView: View {
    let items: [FeedItem]
    let user: User
    @ObservedObject var vm: FeedViewModel
    let topInset: CGFloat
    let onAuthorTap: (String) -> Void

    private let topAnchorId = "feedTopAnchor"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    // Platzhalter in Höhe der Kopfleiste (statt Padding), damit scrollTo(...) genau
                    // auf die Position springt, an der der erste Beitrag UNTER der Kopfleiste beginnt.
                    Color.clear
                        .frame(height: topInset + 4)
                        .id(topAnchorId)
                    ForEach(items) { item in
                        if case .post(let post) = item {
                            ReportedContent(key: "posts/\(post.id)") {
                                PostCard(post: post, user: user, vm: vm, onAuthorTap: onAuthorTap)
                            }
                            .onAppear { if items.suffix(5).contains(where: { $0.id == item.id }) { vm.loadMore() } }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .task(id: vm.searchFocusId) {
                guard let target = vm.searchFocusId else { return }
                await Task.yield()
                proxy.scrollTo(target, anchor: .top)
                vm.searchFocusId = nil
            }
            .refreshable {
                await vm.load(user: user)
            }
            // Kommt ein neuer Beitrag oben hinzu (eigener Beitrag oder Aktualisieren), springt die Liste
            // nach oben, statt an der alten Stelle zu bleiben und den neuen Beitrag zu verstecken.
            .onChange(of: items.first?.id) { _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(topAnchorId, anchor: .top)
                }
            }
        }
    }
}

private struct PostCard: View {
    let post: Post
    let user: User
    @ObservedObject var vm: FeedViewModel
    let onAuthorTap: (String) -> Void

    private var isOwn: Bool { post.authorUid == user.uid }
    private var liked: Bool { vm.isLiked(.post(post), uid: user.uid) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if post.isHiddenByModerator && isOwn {
                Label("Vom Moderator gesperrt – nur für dich sichtbar", systemImage: "eye.slash.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColor.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Button {
                    onAuthorTap(post.authorUid)
                } label: {
                    HStack(spacing: 10) {
                        AuthorAvatar(avatarUrl: post.authorAvatarUrl, username: post.authorUsername, size: 38)
                        UsernameLabel(username: post.authorUsername, isVerified: post.authorIsVerified, font: .subheadline.weight(.bold),uid: post.authorUid, showHandle: true)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)

                if !isOwn {
                    FollowPill(following: vm.followingUids.contains(post.authorUid)) {
                        Task { await vm.toggleFollow(authorUid: post.authorUid, user: user) }
                    }
                }

                ItemMenu(
                    isOwn: isOwn,
                    canDelete: isOwn || user.role == .admin,
                    canModerate: false,
                    isModeratorHidden: post.isHiddenByModerator,
                    onDelete: { Task { await vm.deleteItem(.post(post), user: user) } },
                    onModerate: { Task { await vm.setModeratorHidden(.post(post), hidden: !post.isHiddenByModerator, user: user) } },
                    onBlock: { Task { await vm.blockUser(post.authorUid, user: user) } },
                    onReport: { Task { await vm.reportContent(.post(post)) } },
                    onMore:{vm.setPreference(.post(post),more:true)},
                onLess:{vm.setPreference(.post(post),more:false)},
                authorName: post.authorUsername
                ) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(width: 32, height: 32)
                }
            }

            if post.type == .image, let imageUrl = post.imageUrl, let url = URL(string: imageUrl) {
                // .fit: das ganze Bild bleibt sichtbar, Seitenverhältnis bleibt erhalten, die Höhe passt
                // sich dem Bild an (Hoch-/Quer-/Quadratformat), das Layout wird nicht breiter.
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: .fit)
                    default:
                        Rectangle().fill(AppColor.surfaceElevated).frame(height: 220)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 520)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !post.text.isEmpty {
                Text(post.text)
                    .font(post.type == .text ? .title3.weight(.medium) : .body)
                    .foregroundColor(AppColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let link = firstURL(in: post.text) {
                    LinkPreviewCard(url: link)
                }
            }

            HStack(spacing: 22) {
                Button {
                    Task { await vm.toggleLike(.post(post), user: user) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .foregroundColor(liked ? AppColor.magenta : AppColor.textPrimary)
                        Text("\(post.likeCount)").foregroundColor(AppColor.textSecondary)
                    }
                }
                Button {
                    Task { await vm.openComments(.post(post)) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.right").foregroundColor(AppColor.textPrimary)
                        Text("\(post.commentCount)").foregroundColor(AppColor.textSecondary)
                    }
                }
                ShareLink(item: "Schau dir diesen Beitrag auf Rideverse an: @\(post.authorUsername)\nhttps://cellystudio.de/rideverse/share/post/\(post.id)") {
                    Image(systemName: "square.and.arrow.up").foregroundColor(AppColor.textPrimary)
                }
                Spacer()
            }
            .font(.subheadline)
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }
}
