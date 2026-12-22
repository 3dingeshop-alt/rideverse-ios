import SwiftUI

private enum FollowListKind: Equatable {
    case followers, following
    var title: String { self == .followers ? "Follower" : "Gefolgt" }
}

/// Shows the public follower/following list for a profile.
struct FollowListView: View {
    let ownerUid: String
    let kind: String
    @State private var users: [User] = []
    @State private var ownerProfile: User?
    @State private var isLoading = true
    @State private var failed = false
    @State private var showPrivacySettings = false

    private var listKind: FollowListKind { kind == "Follower" ? .followers : .following }

    var body: some View {
        ZStack {
            RVBackdrop()
            if isLoading {
                ProgressView().tint(AppColor.accent)
            } else if failed {
                ErrorStateView(message: "Die Liste konnte nicht geladen werden.") { Task { await load() } }
            } else if users.isEmpty {
                EmptyStateView(message: listKind == .followers ? "Noch keine Follower." : "Folgt noch niemandem.")
            } else {
                List(users) { user in
                    NavigationLink {
                        UserProfileView(uid: user.uid)
                    } label: {
                        HStack(spacing: 12) {
                            AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 44)
                            UsernameLabel(username: user.username, isVerified: user.isVerified, font: .subheadline.weight(.semibold), prefix: "",uid: user.uid, showHandle: true)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(AppColor.surface)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(listKind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if AuthRepository().currentUserId == ownerUid {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showPrivacySettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Privatsphäre-Einstellungen")
                    .disabled(ownerProfile == nil)
                }
            }
        }
        .sheet(isPresented: $showPrivacySettings) {
            if let ownerProfile {
                NavigationStack {
                    PrivacySettingsView(user: ownerProfile)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(featureText("Fertig", "Done")) { showPrivacySettings = false }
                            }
                        }
                }
                .rideverseAppearance()
            }
        }
        .task { await load() }
    }

    @MainActor private func load() async {
        isLoading = true
        failed = false
        do {
            let social = SocialRepository()
            let ids = try await (listKind == .followers
                ? social.getFollowerUids(of: ownerUid)
                : social.getFollowingUids(of: ownerUid))
            let auth = AuthRepository()
            ownerProfile = try await auth.getUserById(uid: ownerUid)
            users = await withTaskGroup(of: User?.self, returning: [User].self) { group in
                for id in ids { group.addTask { try? await auth.getUserById(uid: id) } }
                var result: [User] = []
                for await user in group { if let user { result.append(user) } }
                return result.sorted { $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending }
            }
        } catch {
            failed = true
        }
        isLoading = false
    }
}
