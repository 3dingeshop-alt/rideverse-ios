import SwiftUI

/// Beiträge als Karten: im Reiter „Beiträge“ und beim Öffnen aus einem Profil. [topInset] schiebt den
/// ersten Beitrag unter die Kopfleiste, damit er nicht verdeckt wird.
struct PostListView: View {
    let items: [FeedItem]
    let user: User
    @ObservedObject var vm: FeedViewModel
    let topInset: CGFloat
    /// Anzeigen zwischen den Beiträgen; nur der Reiter „Beiträge“ übergibt einen eigenen Koordinator.
    @ObservedObject var ads: FeedAdCoordinator = .disabled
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
                    ForEach(ads.pages(items)) { page in
                        switch page {
                        case .item(let item):
                            if case .post(let post) = item {
                                ReportedContent(key: "posts/\(post.id)") {
                                    PostCard(post: post, user: user, vm: vm, onAuthorTap: onAuthorTap)
                                }
                                .onAppear {
                                    vm.watchLikes(item)
                                    vm.onPostShown(item)
                                    vm.loadMoreIfNeeded(after: item.id)
                                    ads.pageShown(item.id, items: items, user: user)
                                }
                            }
                        case .ad(let id, let ad):
                            InlineAdCard(ad: ad, showsMedia: true)
                                .onAppear { ads.pageShown(id, items: items, user: user) }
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
                        AuthorAvatar(avatarUrl: post.authorAvatarUrl, username: post.authorUsername, size: 38, uid: post.authorUid)
                        VStack(alignment: .leading, spacing: 2) {
                            UsernameLabel(username: post.authorUsername, isVerified: post.authorIsVerified, font: .subheadline.weight(.bold),uid: post.authorUid, showHandle: true)
                            Text(rvPostAge(post.createdAtEpochMillis)).font(.caption2).foregroundColor(AppColor.textSecondary)
                        }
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

            if post.type == .image { PostMediaCarousel(post: post) }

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
                        LikeHeart(liked: liked, idleColor: AppColor.textPrimary)
                        RollingCount(value: vm.displayLikeCount(.post(post), uid: user.uid)).foregroundColor(AppColor.textSecondary)
                    }
                }
                Button {
                    vm.openComments(.post(post))
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.right").foregroundColor(AppColor.textPrimary)
                        RollingCount(value: post.commentCount).foregroundColor(AppColor.textSecondary)
                    }
                }
                ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/post/\(post.id)")!, message: Text("@\(post.authorUsername) · RideVerse")) {
                    Image(systemName: "square.and.arrow.up").foregroundColor(AppColor.textPrimary)
                }
                Spacer()
            }
            .font(.subheadline)
            .buttonStyle(RVPressStyle(scale: 0.9))
        }
        .padding(14)
        .rvGlass(cornerRadius: RVRadius.l)
    }
}
