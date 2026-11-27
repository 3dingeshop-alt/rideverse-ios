import SwiftUI
import PhotosUI
import FirebaseFunctions

/// Eigenes Profil im Referenzdesign: Kopf mit Name/@-ID/Zahlen, Inhalteraster; alle Einstellungen im ☰-Menü (`ProfileMenuView`).
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var showBannerActions = false
    @State private var systemAccount = false
    @State private var myPosts:[Post]=[]
    @State private var myVideos: [ShortVideo] = []
    @ObservedObject private var uploads = VideoUploadStatus.shared
    @State private var showUsernameEditor = false
    @State private var showBioEditor = false
    @State private var bioDraft = ""
    @State private var cropImage: UIImage?
    @State private var usernameDraft = ""
    @State private var showAdvent = false
    @ObservedObject private var router = ProfileRouter.shared
    @StateObject private var likeTotal = ProfileLikeTotal()

    private let feedRepo = FeedRepository()

    /// Push/Widget „Adventskalender“: Karte öffnen, sobald das Profil sichtbar ist.
    private func consumeAdventRequest() {
        guard router.pendingAdvent else { return }
        router.pendingAdvent = false
        showAdvent = true
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            if !systemAccount {banner(user)}
                            topBar(user)
                            if systemAccount {SystemAccountIdentity(user:user,own:true)} else {
                                header(user)
                                AdventProfileCard { showAdvent = true }
                                SystemAccountProfile(uid: user.uid, own: true)
                                ProfileMediaGrid(videos:ownVideos,posts:myPosts,own:true,onToggleSpotlight:toggleSpotlight)
                            }
                        }
                    }
                    .task(id: user.uid) { await likeTotal.load(uid: user.uid) }
                    .task(id: user.uid) {
                        let response=try? await Functions.functions(region:"europe-west3").httpsCallable("getModerationAssistantProfile").call(["targetUid":user.uid])
                        systemAccount=(response?.data as? [String:Any])?["systemAccount"] as? Bool ?? false
                        if let videos = try? await feedRepo.getShortsByAuthor(uid: user.uid) { myVideos = videos }
                        if let posts=try? await feedRepo.getPostsByAuthor(uid:user.uid){myPosts=posts}
                    }
                    .refreshable {
                        if let videos = try? await feedRepo.getShortsByAuthor(uid: user.uid) { myVideos = videos }
                        if let posts = try? await feedRepo.getPostsByAuthor(uid: user.uid) { myPosts = posts }
                    }
                } else {
                    EmptyStateView(message: NSLocalizedString("Kein Profil geladen.", comment: ""))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showAdvent) { AdventView() }
            .onAppear { consumeAdventRequest() }
            .onChange(of: router.pendingAdvent) { _ in consumeAdventRequest() }
        }
        .toast($auth.toastMessage, isError: true)
        .onChange(of: avatarItem) { item in
            Task { await uploadAvatar(item) }
        }
        .onChange(of: bannerItem) { item in
            Task { await uploadBanner(item) }
        }
        .confirmationDialog(featureText("Profilbanner", "Profile banner"), isPresented: $showBannerActions, titleVisibility: .visible) {
            if auth.currentUser?.bannerUrl != nil {
                Button(featureText("Banner entfernen", "Remove banner"), role: .destructive) { Task { await auth.removeBanner() } }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { cropImage != nil }, set: { if !$0 { cropImage = nil } })) {
            if let image = cropImage {
                AvatarCropView(image: image, onCancel: { cropImage = nil }) { cropped in
                    cropImage = nil
                    if let jpeg = CreatePostSheet.downscaledJPEG(cropped, maxDimension: 800) { Task { await auth.updateAvatar(jpegData: jpeg) } }
                }
            }
        }
        .sheet(isPresented: $showBioEditor) {
            BioEditorSheet(text: $bioDraft) { saved in Task { await auth.updateBio(saved) } }
                .presentationDetents([.medium])
        }
        .alert(featureText("Benutzername ändern", "Change username"), isPresented: $showUsernameEditor) {
            TextField(featureText("Benutzername (@…)", "Username (@…)"), text: $usernameDraft)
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

    /// Profilbanner (wie TikTok/Instagram) – optional, tippen lädt ein neues Bild hoch. Der
    /// "..."-Knopf liegt als eigenständiges Geschwister-Element über dem Bild, NICHT verschachtelt
    /// im PhotosPicker-Button (zwei ineinander verschachtelte Tipp-Ziele wären nicht zuverlässig).
    private func banner(_ user: User) -> some View {
        ZStack(alignment: .topTrailing) {
            PhotosPicker(selection: $bannerItem, matching: .images) {
                Group {
                    if let url = user.bannerUrl, let imageUrl = URL(string: url) {
                        RVBannerImage(url: imageUrl, height: 168)
                    } else {
                        RVBannerPlaceholder(height: 88)
                    }
                }
            }
            .buttonStyle(.plain)
            .rvBannerFade()
            .accessibilityLabel(featureText("Profilbanner ändern", "Change profile banner"))
            if user.bannerUrl != nil {
                Button { showBannerActions = true } label: {
                    Image(systemName: "ellipsis").font(.caption.weight(.bold)).foregroundColor(.white)
                        .frame(width: 28, height: 28).background(Color.black.opacity(0.4), in: Circle())
                }
                .padding(8)
            }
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
                    UsernameLabel(username: user.username, isVerified: user.isVerified, font: .system(size: 26, weight: .bold), color: AppColor.textPrimary, prefix: "", uid: user.uid, greenBadgeUntilEpochMillis: user.greenBadgeUntilEpochMillis)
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
            HStack(spacing: user.uid == OnlinePresenceConfiguration.ownerUID ? RVSpacing.m : RVSpacing.xxl) {
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { stat(user.followingCount, "Gefolgt") }.buttonStyle(.plain)
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { stat(user.followerCount, "Follower") }.buttonStyle(.plain)
                stat(likeTotal.display(localSum: ownVideos.reduce(0) { $0 + $1.likeCount } + myPosts.reduce(0) { $0 + $1.likeCount }), "Likes")
                if user.uid == OnlinePresenceConfiguration.ownerUID { OwnerOnlineStat(uid: user.uid) }
            }
            if !user.bio.isEmpty { ProfileBio(text: user.bio) }
            CommunityBadgeRow(badges: user.profileBadges)
            let canChangeUsername = user.usernameChangedAtEpochMillis.map {
                $0 <= 0 || Date().timeIntervalSince1970 * 1000 >= Double($0 + usernameChangeCooldownMillis)
            } ?? true
            HStack(spacing: RVSpacing.s) {
                Button {
                    usernameDraft = user.username
                    showUsernameEditor = true
                } label: {
                    Text(canChangeUsername ? featureText("Benutzername ändern", "Change username") : featureText("Wieder änderbar am ", "Change again on ") + usernameChangeDate(user.usernameChangedAtEpochMillis))
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(canChangeUsername ? AppColor.textPrimary : AppColor.textSecondary)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 7)
                        .background(AppColor.surfaceElevated, in: Capsule())
                }
                .disabled(!canChangeUsername)
                Button { bioDraft = user.bio; showBioEditor = true } label: {
                    Text(user.bio.isEmpty ? featureText("Bio hinzufügen", "Add bio") : featureText("Bio bearbeiten", "Edit bio"))
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 7)
                        .background(AppColor.surfaceElevated, in: Capsule())
                }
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

    /// Profilbilder sind rund: mittiger Quadrat-Ausschnitt (wie Android `JpegImagePreparer`).
    private static func centerSquare(_ image: UIImage) -> UIImage {
        let normalized = image.imageOrientation == .up ? image : UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
        guard let cg = normalized.cgImage else { return image }
        let side = min(cg.width, cg.height)
        let rect = CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: normalized.scale, orientation: .up)
    }

    private func uploadAvatar(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        // Zuerst zuschneiden (Zoom/Verschieben), danach läuft der normale Upload.
        avatarItem = nil
        cropImage = image
    }

    private func uploadBanner(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 1600) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        await auth.updateBanner(jpegData: jpeg)
    }

    /// Video oder Beitrag als "Spotlight" anheften/lösen (siehe ProfileViewModel.toggleSpotlight, Android).
    private func toggleSpotlight(_ kind: String, _ id: String) {
        let currentlySpotlighted = myVideos.filter { $0.isSpotlight }.count + myPosts.filter { $0.isSpotlight }.count
        let isVideo = kind == "video"
        let alreadyOn = isVideo ? myVideos.first(where: { $0.id == id })?.isSpotlight == true : myPosts.first(where: { $0.id == id })?.isSpotlight == true
        let turningOn = !alreadyOn
        if turningOn && currentlySpotlighted >= spotlightLimit {
            auth.toastMessage = String(format: NSLocalizedString("profile_spotlight_limit_reached", comment: "Spotlight limit"), spotlightLimit)
            return
        }
        Task {
            do {
                if isVideo {
                    try await feedRepo.setShortSpotlight(shortId: id, spotlight: turningOn)
                    if let index = myVideos.firstIndex(where: { $0.id == id }) { myVideos[index].isSpotlight = turningOn }
                } else {
                    try await feedRepo.setPostSpotlight(postId: id, spotlight: turningOn)
                    if let index = myPosts.firstIndex(where: { $0.id == id }) { myPosts[index].isSpotlight = turningOn }
                }
            } catch {
                auth.toastMessage = error.localizedDescription
            }
        }
    }
}

/// Höchstens so viele eigene Inhalte können gleichzeitig als "Spotlight" angeheftet sein (Android: SPOTLIGHT_LIMIT).
let spotlightLimit = 3

private let usernameChangeCooldownMillis: Int64 = 14 * 24 * 60 * 60 * 1000

private func usernameChangeDate(_ changedAt: Int64?) -> String {
    guard let changedAt, changedAt > 0 else { return NSLocalizedString("in 14 Tagen", comment: "") }
    let date = Date(timeIntervalSince1970: Double(changedAt + usernameChangeCooldownMillis) / 1000)
    return date.formatted(date: .abbreviated, time: .omitted)
}
