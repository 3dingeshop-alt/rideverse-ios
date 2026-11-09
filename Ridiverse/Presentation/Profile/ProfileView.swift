import SwiftUI
import PhotosUI

/// Eigenes Profil im Referenzdesign: Kopf mit Name/@-ID/Zahlen, Inhalteraster; alle Einstellungen im ☰-Menü (`ProfileMenuView`).
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var avatarItem: PhotosPickerItem?
    @State private var myPosts:[Post]=[]
    @State private var myVideos: [ShortVideo] = []
    @ObservedObject private var uploads = VideoUploadStatus.shared
    @State private var showUsernameEditor = false
    @State private var usernameDraft = ""

    private let feedRepo = FeedRepository()

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            topBar(user)
                            header(user)
                            ProfileMediaGrid(videos:ownVideos,posts:myPosts,own:true)
                        }
                    }
                    .task(id: user.uid) {
                        repeat {
                            if let videos = try? await feedRepo.getShortsByAuthor(uid: user.uid) { myVideos = videos }
                            if let posts=try? await feedRepo.getPostsByAuthor(uid:user.uid){myPosts=posts}
                            try? await Task.sleep(nanoseconds: 10_000_000_000)
                        } while !Task.isCancelled
                    }
                } else {
                    EmptyStateView(message: NSLocalizedString("Kein Profil geladen.", comment: ""))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .toast($auth.toastMessage, isError: true)
        .onChange(of: avatarItem) { item in
            Task { await uploadAvatar(item) }
        }
        .alert(featureText("Atlas-ID ändern", "Change Atlas ID"), isPresented: $showUsernameEditor) {
            TextField("Atlas ID", text: $usernameDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") {
                Task { await auth.updateUsername(usernameDraft) }
            }
            .disabled(usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || usernameDraft.trimmingCharacters(in: .whitespacesAndNewlines).count > 24)
        } message: {
            Text("3–24 Zeichen: Buchstaben, Zahlen, Punkt oder Unterstrich. Eine Änderung ist alle 14 Tage möglich.")
        }
    }

    /// Obere Leiste wie im Referenzdesign: links Anzeigename bearbeiten, rechts ☰-Menü.
    private func topBar(_ user: User) -> some View {
        HStack {
            NavigationLink { CommunityToolsView(mode: "name", user: user) } label: {
                Image(systemName: "pencil").font(.system(size: 19, weight: .semibold)).foregroundColor(AppColor.textPrimary).frame(width: 40, height: 40)
            }
            .accessibilityLabel(featureText("Anzeigename ändern", "Change display name"))
            Spacer()
            NavigationLink { ProfileMenuView() } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundColor(AppColor.textPrimary).frame(width: 40, height: 40)
            }
            .accessibilityLabel(featureText("Menü", "Menu"))
        }
        .padding(.horizontal, RVSpacing.s)
        .padding(.top, RVSpacing.xs)
    }

    private func header(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            HStack(alignment: .center, spacing: RVSpacing.l) {
                VStack(alignment: .leading, spacing: RVSpacing.xs) {
                    UsernameLabel(username: user.username, isVerified: user.isVerified, font: .system(size: 28, weight: .bold), color: AppColor.textPrimary, prefix: "", uid: user.uid)
                    Text("@" + user.username).font(.subheadline).foregroundColor(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PhotosPicker(selection: $avatarItem, matching: .images) {
                    AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 84)
                        .overlay(Circle().stroke(AppColor.separator, lineWidth: 1))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus").font(.caption.weight(.bold)).foregroundColor(AppColor.onBrand)
                                .frame(width: 26, height: 26).background(AppColor.brandGradient, in: Circle())
                                .overlay(Circle().stroke(AppColor.background, lineWidth: 2))
                        }
                }
                .accessibilityLabel(featureText("Profilbild ändern", "Change profile picture"))
            }
            HStack(spacing: RVSpacing.xxl) {
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { stat(user.followingCount, "Gefolgt") }.buttonStyle(.plain)
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { stat(user.followerCount, "Follower") }.buttonStyle(.plain)
            }
            CommunityBadgeRow(badges: user.profileBadges)
            let canChangeUsername = user.usernameChangedAtEpochMillis.map {
                $0 <= 0 || Date().timeIntervalSince1970 * 1000 >= Double($0 + usernameChangeCooldownMillis)
            } ?? true
            HStack(spacing: RVSpacing.s) {
                Button {
                    usernameDraft = user.username
                    showUsernameEditor = true
                } label: {
                    Text(canChangeUsername ? featureText("Atlas-ID ändern", "Change Atlas ID") : featureText("Wieder änderbar am ", "Change again on ") + usernameChangeDate(user.usernameChangedAtEpochMillis))
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(canChangeUsername ? AppColor.textPrimary : AppColor.textSecondary)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 7)
                        .background(AppColor.surfaceElevated, in: Capsule())
                }
                .disabled(!canChangeUsername)
                if user.isPlus {
                    Label("Plus", systemImage: "sparkles").font(.footnote.weight(.semibold)).foregroundColor(AppColor.onBrand)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 7)
                        .background(AppColor.brandGradient, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, RVSpacing.xl)
        .padding(.top, RVSpacing.s)
        .padding(.bottom, RVSpacing.l)
    }

    private func stat(_ count: Int64, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(count)").font(.system(size: 20, weight: .bold)).foregroundColor(AppColor.textPrimary)
            Text(NSLocalizedString(label, comment: "")).font(.subheadline).foregroundColor(AppColor.textSecondary)
        }
    }

    private var ownVideos: [ShortVideo] {
        let local = uploads.videos.filter { draft in
            draft.authorUid == auth.currentUser?.uid && !myVideos.contains(where: { $0.id == draft.id && ["ready", "failed"].contains($0.processingStatus) })
        }
        return (myVideos + local).reduce(into: [String: ShortVideo]()) { $0[$1.id] = $1 }.values.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
    }

    private func uploadAvatar(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 800) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        await auth.updateAvatar(jpegData: jpeg)
    }
}

private let usernameChangeCooldownMillis: Int64 = 14 * 24 * 60 * 60 * 1000

private func usernameChangeDate(_ changedAt: Int64?) -> String {
    guard let changedAt, changedAt > 0 else { return NSLocalizedString("in 14 Tagen", comment: "") }
    let date = Date(timeIntervalSince1970: Double(changedAt + usernameChangeCooldownMillis) / 1000)
    return date.formatted(date: .abbreviated, time: .omitted)
}
