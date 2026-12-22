import SwiftUI

@MainActor
final class UserProfileViewModel: ObservableObject {
    let uid: String

    @Published var user: User?
    @Published var isLoading = true
    @Published var loadError: String?
    @Published var shorts: [ShortVideo] = []
    @Published var posts: [Post] = []
    @Published var isFollowing = false
    @Published var isBlocked = false
    /// Freundschaft mit Bestätigung (Server `friendships.js`): keine, angefragt, Anfrage an mich, Freunde.
    @Published var friendState: FriendState = .none
    @Published var toast: String?

    private let auth = AuthRepository()
    private let social = SocialRepository()
    private let feed = FeedRepository()

    init(uid: String) {
        self.uid = uid
    }

    func load() async {
        await ReportVisibility.shared.refresh()
        isLoading = true
        loadError = nil
        do {
            user = try await auth.getUserById(uid: uid)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
        shorts = (try? await feed.getShortsByAuthor(uid: uid)) ?? []
        posts = (try? await feed.getPostsByAuthor(uid: uid)) ?? []
        isFollowing = (try? await social.isFollowing(targetUid: uid)) ?? false
        isBlocked = ((try? await social.getBlockedUids()) ?? []).contains(uid)
        friendState = (try? await FriendRepository.shared.status(uid: uid)) ?? .none
    }

    /// Freund anfragen / Anfrage annehmen / Anfrage zurückziehen / Freundschaft beenden – je nach Zustand.
    func friendAction() async {
        do {
            switch friendState {
            case .none: friendState = try await FriendRepository.shared.request(uid: uid)
            case .incoming: friendState = try await FriendRepository.shared.respond(uid: uid, accept: true)
            case .requested, .friends: friendState = try await FriendRepository.shared.remove(uid: uid)
            }
        } catch { toast = error.localizedDescription }
    }

    func declineFriendRequest() async {
        do { friendState = try await FriendRepository.shared.respond(uid: uid, accept: false) } catch { toast = error.localizedDescription }
    }

    func toggleFollow() async {
        let was = isFollowing
        isFollowing = !was
        do {
            if was {
                try await social.unfollow(targetUid: uid)
            } else {
                try await social.follow(targetUid: uid)
            }
            if var current = user {
                current.followerCount = max(0, current.followerCount + (was ? -1 : 1))
                user = current
            }
        } catch {
            isFollowing = was
            toast = "Folgen konnte nicht gespeichert werden."
        }
    }

    func toggleBlock() async {
        let was = isBlocked
        isBlocked = !was
        do {
            if was {
                try await social.unblockUser(blockedUid: uid)
                toast = "Blockierung aufgehoben."
            } else {
                try await social.blockUser(blockedUid: uid)
                toast = "Nutzer blockiert."
            }
        } catch {
            isBlocked = was
            toast = "Aktion fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func reportProfile() async {
        guard let reason = await ReportReasonPrompt.ask() else { return }
        do {
            try await FeedRepository().reportProfile(uid: uid, reason: reason)
            ReportVisibility.shared.mark("users/\(uid)")
            toast = NSLocalizedString("report_sent", comment: "Report submitted")
        } catch { toast = error.localizedDescription }
    }
}

/// Profilseite eines ANDEREN Nutzers (erreichbar per Tipp auf Name/Profilbild).
struct UserProfileView: View {
    @EnvironmentObject private var session: AuthViewModel
    @StateObject private var vm: UserProfileViewModel
    @StateObject private var likeTotal = ProfileLikeTotal()

    init(uid: String) {
        _vm = StateObject(wrappedValue: UserProfileViewModel(uid: uid))
    }

    var body: some View {
        ZStack {
            RVBackdrop()
            if vm.isLoading && vm.user == nil {
                ProgressView().tint(AppColor.accent)
            } else if let error = vm.loadError {
                ErrorStateView(message: error) { Task { await vm.load() } }
            } else if let user = vm.user {
                // Wie Android: ein einziger normaler, scrollbarer Profilaufbau für jedes Konto.
                ReportedContent(key: "users/\(user.uid)") { ScrollView {
                    VStack(spacing: 0) {
                        if let banner = user.bannerUrl, let bannerURL = URL(string: banner) {
                            RVBannerImage(url: bannerURL, height: 150 + DeviceSafeArea.top)
                                .rvBannerFade()
                                .frame(height: 150 + DeviceSafeArea.top)
                                .ignoresSafeArea(edges: .top)
                        } else {
                            // Ohne Banner gleicher Platz wie beim eigenen Profil, sonst rutscht das Profilbild unter Statusleiste/Dynamic Island.
                            RVBannerPlaceholder(height: 110 + DeviceSafeArea.top, showsHint: false)
                                .rvBannerFade()
                                .frame(height: 110 + DeviceSafeArea.top)
                                .ignoresSafeArea(edges: .top)
                        }
                        header(user)
                        ProfileMediaGrid(videos:vm.shorts,posts:vm.posts)
                    }
                }.ignoresSafeArea(edges: .top) }
            } else {
                EmptyStateView(message: "Dieses Profil existiert nicht mehr.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if let user = vm.user {
                    ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/profile/\(user.uid)")!) {
                        Image(systemName: "square.and.arrow.up").foregroundColor(AppColor.textPrimary)
                    }
                    .accessibilityLabel(featureText("Profil teilen", "Share profile"))
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if let user = vm.user, user.uid != session.currentUser?.uid { moreMenu }
            }
        }
        .toast($vm.toast)
        .task { await vm.load() }
        .task(id: vm.uid) { await likeTotal.load(uid: vm.uid) }
    }

    /// Seltene Aktionen (Melden, Blockieren) liegen wie bei TikTok im „…“-Menü.
    private var moreMenu: some View {
        Menu {
            Button { Task { await vm.reportProfile() } } label: { Label("Profil melden", systemImage: "flag") }
            Button(role: vm.isBlocked ? nil : .destructive) { Task { await vm.toggleBlock() } } label: {
                // Zwei Literale statt Bedingungsausdruck, damit beide Texte übersetzt werden.
                if vm.isBlocked { Label("Entblocken", systemImage: "hand.raised") }
                else { Label("Blockieren", systemImage: "hand.raised") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary)
        }
        .accessibilityLabel(featureText("Mehr", "More"))
    }

    /// Gleicher Aufbau wie das eigene Profil: Bild links, Knöpfe rechts daneben, darunter Name, Bio, Zahlenleiste, Fahrzeuge und Abzeichen.
    private func header(_ user: User) -> some View {
        let isOther = user.uid != session.currentUser?.uid
        return VStack(alignment: .leading, spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                HStack(alignment: .center, spacing: RVSpacing.m) {
                    AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 80, uid: user.uid)
                        .overlay(Circle().stroke(AppColor.background, lineWidth: 2))
                    Spacer(minLength: 0)
                    HStack(spacing: RVSpacing.s) {
                        Button { Task { await vm.toggleFollow() } } label: {
                            actionLabel(vm.isFollowing ? "Folge ich" : "Folgen", primary: !vm.isFollowing)
                        }
                        if vm.isBlocked {
                            Button { Task { await vm.toggleBlock() } } label: { actionLabel("Entblocken", primary: false) }
                        } else {
                            NavigationLink { ChatView(otherUid: user.uid) } label: { actionLabel("Nachricht", primary: false) }
                            if isOther {
                                // Freundschaft mit Bestätigung: erst wenn beide zugestimmt haben, gilt man für die Freunde-Karte als Freund.
                                Button { Task { await vm.friendAction() } } label: {
                                    Image(systemName: vm.friendState == .friends ? "person.fill.checkmark" : vm.friendState == .requested ? "clock" : "person.badge.plus")
                                        .font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                                        .frame(width: 44, height: 36)
                                        .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                                }
                                .accessibilityLabel(friendLabel)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 2) {
                    UsernameLabel(username: user.username, isVerified: user.isVerified, font: RVType.person, color: AppColor.textPrimary, prefix: "", uid: user.uid, greenBadgeUntilEpochMillis: user.greenBadgeUntilEpochMillis)
                    Text("@" + user.username).font(.subheadline).foregroundColor(AppColor.textSecondary)
                }
                if !vm.isBlocked && isOther && vm.friendState == .incoming {
                    HStack(spacing: RVSpacing.s) {
                        Button { Task { await vm.friendAction() } } label: { actionLabel(LocalizedStringKey(featureText("Freundschaft annehmen", "Accept friend request")), primary: true) }
                        Button { Task { await vm.declineFriendRequest() } } label: { actionLabel(LocalizedStringKey(featureText("Ablehnen", "Decline")), primary: false) }
                    }
                    .buttonStyle(.plain)
                } else if !vm.isBlocked && isOther && vm.friendState != .none {
                    Text(friendLabel).font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                if !user.bio.isEmpty { ProfileBio(text: user.bio) }
                RVStatStrip {
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { RVStat(value: "\(user.followingCount)", label: featureText("Gefolgt", "Following")) }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { RVStat(value: "\(user.followerCount)", label: "Follower") }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    RVStat(value: "\(likeTotal.display(localSum: vm.shorts.reduce(0) { $0 + $1.likeCount } + vm.posts.reduce(0) { $0 + $1.likeCount }))", label: "Likes").frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, RVSpacing.l)
            if !user.vehicleCategories.isEmpty {
                ViewThatFits(in: .horizontal) {
                    vehicleChips(user)
                    ScrollView(.horizontal, showsIndicators: false) { vehicleChips(user) }
                }
            }
            CommunityBadgeRow(badges: user.profileBadges)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, RVSpacing.m)
        .padding(.bottom, RVSpacing.l)
    }

    private var friendLabel: String {
        switch vm.friendState {
        case .none: return featureText("Freund hinzufügen", "Add friend")
        case .requested: return featureText("Angefragt – zurückziehen", "Requested – withdraw")
        case .incoming: return featureText("Freundschaft annehmen", "Accept friend request")
        case .friends: return featureText("Freunde ✓", "Friends ✓")
        }
    }

    private func vehicleChips(_ user: User) -> some View {
        HStack(spacing: RVSpacing.s) {
            ForEach(user.vehicleCategories) { VehicleCategoryChip(category: $0) }
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private func actionLabel(_ title: LocalizedStringKey, primary: Bool) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundColor(primary ? AppColor.onBrand : AppColor.textPrimary)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, RVSpacing.m).padding(.vertical, 9)
            .background(primary ? AppColor.pulse : AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundColor(AppColor.textPrimary)
            .padding(.top, 10)
    }

    private func contentRow(icon: String, title: String, likes: Int, comments: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(AppColor.accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2).font(.subheadline).foregroundColor(AppColor.textPrimary)
                Text(String(format: NSLocalizedString("profile_other_likes_comments", comment: "Like and comment counts"), likes, comments))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Spacer()
        }
        .padding(12)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
