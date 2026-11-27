import SwiftUI
import FirebaseFunctions

@MainActor
final class UserProfileViewModel: ObservableObject {
    let uid: String

    @Published var user: User?
    @Published var isLoading = true
    @Published var systemAccount = false
    @Published var officialAccount=false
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
            let result = try? await Functions.functions(region:"europe-west3").httpsCallable("getModerationAssistantProfile").call(["targetUid":uid])
            officialAccount=(result?.data as? [String:Any])?["officialAccount"] as? Bool ?? false
            systemAccount = (result?.data as? [String:Any])?["systemAccount"] as? Bool ?? false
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
            } else if let user = vm.user, vm.systemAccount {
                SystemAccountIdentity(user:user,own:false)
            } else if let user = vm.user {
                ReportedContent(key: "users/\(user.uid)") { ScrollView {
                    VStack(spacing: 0) {
                        // Profilbanner ist für alle sichtbar (nicht nur im eigenen Profil).
                        if let banner = user.bannerUrl, let bannerURL = URL(string: banner) {
                            RVBannerImage(url: bannerURL, height: 168 + 44)
                        }
                        header(user)
                        SystemAccountProfile(uid: user.uid, own: false)
                        ProfileMediaGrid(videos:vm.shorts,posts:vm.posts)
                        .padding(16)
                    }
                }
                .ignoresSafeArea(edges: .top) }
            } else {
                EmptyStateView(message: "Dieses Profil existiert nicht mehr.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toast($vm.toast)
        .task { await vm.load() }
        .task(id: vm.uid) { await likeTotal.load(uid: vm.uid) }
    }

    private func header(_ user: User) -> some View {
        VStack(spacing: 12) {
            if user.uid != session.currentUser?.uid {
                Button { Task { await vm.reportProfile() } } label: { Label("Profil melden", systemImage: "flag") }
                    .foregroundColor(AppColor.textSecondary)
            }
            HStack(spacing:20) {
                VStack(alignment:.leading,spacing:12) {
                    UsernameLabel(username:user.username,isVerified:user.isVerified,font:.system(size:26,weight:.bold),color:AppColor.textPrimary,prefix:"",uid: user.uid, greenBadgeUntilEpochMillis: user.greenBadgeUntilEpochMillis)
                    Text("@"+user.username).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    if !user.bio.isEmpty { ProfileBio(text: user.bio) }
                    CommunityBadgeRow(badges:user.profileBadges)
                    HStack(spacing:24) {
                        NavigationLink {FollowListView(ownerUid:user.uid,kind:"Follower")} label:{profileStat(user.followerCount,"Follower")}.buttonStyle(.plain)
                        NavigationLink {FollowListView(ownerUid:user.uid,kind:"Gefolgt")} label:{profileStat(user.followingCount,"Gefolgt")}.buttonStyle(.plain)
                        profileStat(likeTotal.display(localSum: vm.shorts.reduce(0){$0+$1.likeCount}+vm.posts.reduce(0){$0+$1.likeCount}),"Likes")
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
                AuthorAvatar(avatarUrl:user.avatarUrl,username:user.username,size:80)
            }.padding(.horizontal,20)
            if !user.vehicleCategories.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) {
                    ForEach(user.vehicleCategories) { VehicleCategoryChip(category: $0) }
                } }
            }
            HStack(spacing: 10) {
                if vm.isFollowing {
                    RidiverseSecondaryButton(title: "Folge ich") { Task { await vm.toggleFollow() } }
                } else {
                    RidiversePrimaryButton(title: "Folgen") { Task { await vm.toggleFollow() } }
                }
                if !vm.officialAccount {RidiverseSecondaryButton(title: vm.isBlocked ? "Entblocken" : "Blockieren", isDestructive: !vm.isBlocked) {
                    Task { await vm.toggleBlock() }
                }}
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            if !vm.isBlocked && user.uid != session.currentUser?.uid {
                // Freundschaft mit Bestätigung: erst wenn beide zugestimmt haben, gilt man für die Freunde-Karte als Freund.
                HStack(spacing: 10) {
                    let label: String = {
                        switch vm.friendState {
                        case .none: return featureText("Freund hinzufügen", "Add friend")
                        case .requested: return featureText("Angefragt – zurückziehen", "Requested – withdraw")
                        case .incoming: return featureText("Freundschaft annehmen", "Accept friend request")
                        case .friends: return featureText("Freunde ✓", "Friends ✓")
                        }
                    }()
                    if vm.friendState == .none || vm.friendState == .incoming {
                        RidiversePrimaryButton(title: LocalizedStringKey(label)) { Task { await vm.friendAction() } }
                    } else {
                        RidiverseSecondaryButton(title: LocalizedStringKey(label)) { Task { await vm.friendAction() } }
                    }
                    if vm.friendState == .incoming {
                        RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Ablehnen", "Decline")), isDestructive: true) { Task { await vm.declineFriendRequest() } }
                    }
                }
                .padding(.horizontal, 20)
            }
            if !vm.isBlocked {
                NavigationLink {
                    ChatView(otherUid: user.uid)
                } label: {
                    Text("Nachricht")
                        .font(.headline)
                        .foregroundColor(AppColor.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m + 2, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
        .padding(.bottom, 24)
        .background(RVBackdrop())
    }

    private func profileStat(_ count: Int64, _ title: String) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.system(size:20,weight:.bold)).foregroundColor(AppColor.textPrimary)
            Text(title).font(.subheadline).foregroundColor(AppColor.textSecondary)
        }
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
