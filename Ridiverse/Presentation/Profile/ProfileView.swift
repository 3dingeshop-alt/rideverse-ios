import SwiftUI
import PhotosUI
import FirebaseFunctions

/// Eigenes Profil im Referenzdesign: Kopf mit Name/@-ID/Zahlen, Inhalteraster; alle Einstellungen im ☰-Menü (`ProfileMenuView`).
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var showBannerActions = false
    @State private var showAvatarActions = false
    @State private var systemAccount = false
    @State private var myPosts:[Post]=[]
    @State private var myVideos: [ShortVideo] = []
    @ObservedObject private var uploads = VideoUploadStatus.shared
    @State private var showUsernameEditor = false
    @State private var showBioEditor = false
    @State private var showNameEditor = false
    @State private var bioDraft = ""
    @State private var cropImage: UIImage?
    @State private var usernameDraft = ""
    @State private var showAdvent = false
    @State private var showWorkshop = false
    @State private var workshopSection = WorkshopSection.garage
    @ObservedObject private var router = ProfileRouter.shared
    @StateObject private var likeTotal = ProfileLikeTotal()

    private let feedRepo = FeedRepository()

    /// Push/Widget „Adventskalender“: Karte öffnen, sobald das Profil sichtbar ist.
    private func consumeAdventRequest() {
        guard router.pendingAdvent else { return }
        router.pendingAdvent = false
        if FeatureSwitch.advent { showAdvent = true }
    }

    private func consumeWorkshopRequest() {
        guard let section = router.pendingWorkshop else { return }
        router.pendingWorkshop = nil
        workshopSection = section
        showWorkshop = true
    }

    /// Höhe der Statusleiste bzw. Dynamic Island.
    private static var topInset: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }?.safeAreaInsets.top ?? 47
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            if !systemAccount {
                                // Banner bis hinter die Dynamic Island; Teilen und Menü liegen darauf.
                                banner(user).overlay(alignment: .top) { topBar(user).padding(.top, Self.topInset) }
                            } else {
                                topBar(user).padding(.top, Self.topInset)
                            }
                            if systemAccount {SystemAccountIdentity(user:user,own:true)} else {
                                header(user)
                                ProfileQuickLinks(user: user) { workshopSection = .garage; showWorkshop = true }
                                if FeatureSwitch.advent { AdventProfileCard { showAdvent = true } }
                                SystemAccountProfile(uid: user.uid, own: true)
                                ProfileMediaGrid(videos:ownVideos,posts:myPosts,own:true,onToggleSpotlight:toggleSpotlight)
                            }
                        }
                    }
                    .ignoresSafeArea(edges: .top)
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
            .navigationDestination(isPresented: $showWorkshop) { WorkshopView(section: workshopSection) }
            .onAppear { consumeAdventRequest(); consumeWorkshopRequest() }
            .onChange(of: router.pendingWorkshop) { _ in consumeWorkshopRequest() }
            .onChange(of: router.rootRequest) { _ in showWorkshop = false; showAdvent = false }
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
        .confirmationDialog(featureText("Profilbild", "Profile picture"), isPresented: $showAvatarActions, titleVisibility: .visible) {
            if auth.currentUser?.avatarUrl != nil {
                Button(featureText("Profilbild entfernen", "Remove profile picture"), role: .destructive) { Task { await auth.removeAvatar() } }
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
                        RVBannerImage(url: imageUrl, height: 150 + Self.topInset)
                    } else {
                        RVBannerPlaceholder(height: 110 + Self.topInset)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
    }

    /// V3-Kopfzeile wie TikTok: links Teilen, mittig der @-Name, rechts ☰-Menü.
    private func topBar(_ user: User) -> some View {
        HStack {
            ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/profile/\(user.uid)")!) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold)).foregroundColor(.white).frame(width: 40, height: 40).background(Color.black.opacity(0.4), in: Circle())
            }
            .accessibilityLabel(featureText("Profil teilen", "Share profile"))
            Spacer()
            NavigationLink { ProfileMenuView() } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .semibold)).foregroundColor(.white).frame(width: 40, height: 40).background(Color.black.opacity(0.4), in: Circle())
            }
            .accessibilityLabel(featureText("Menü", "Menu"))
        }
        .padding(.horizontal, RVSpacing.s)
        .padding(.top, RVSpacing.xs)
    }

    /// V3-Profilkopf wie TikTok: Bild mittig, Name, drei Zahlen, „Profil bearbeiten“ + „Teilen“, Bio und Abzeichen.
    /// Alle bisherigen Bearbeitungswege (Anzeigename, Benutzername, Bio, Profilbild) bleiben – gebündelt hinter „Profil bearbeiten“.
    private func header(_ user: User) -> some View {
        let canChangeUsername = user.usernameChangedAtEpochMillis.map {
            $0 <= 0 || Date().timeIntervalSince1970 * 1000 >= Double($0 + usernameChangeCooldownMillis)
        } ?? true
        return VStack(spacing: RVSpacing.m) {
            // "..."-Knopf als eigenständiges Geschwister-Element über dem Bild, nicht verschachtelt im
            // PhotosPicker-Button (gleiches Muster wie beim Banner weiter oben).
            ZStack(alignment: .topTrailing) {
                PhotosPicker(selection: $avatarItem, matching: .images) {
                    AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 96)
                        .overlay(Circle().stroke(AppColor.background, lineWidth: 3))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundColor(AppColor.onBrand)
                                .frame(width: 28, height: 28).background(AppColor.pulse, in: Circle())
                                .overlay(Circle().stroke(AppColor.background, lineWidth: 2.5))
                        }
                }
                .accessibilityLabel(featureText("Profilbild ändern", "Change profile picture"))
                if user.avatarUrl != nil {
                    Button { showAvatarActions = true } label: {
                        Image(systemName: "ellipsis").font(.caption2.weight(.bold)).foregroundColor(.white)
                            .frame(width: 22, height: 22).background(Color.black.opacity(0.5), in: Circle())
                    }
                    .offset(x: 2, y: -2)
                    .accessibilityLabel(featureText("Profilbild-Optionen", "Profile picture options"))
                }
            }
            UsernameLabel(username: user.username, isVerified: user.isVerified, font: .title3.weight(.bold), color: AppColor.textPrimary, prefix: "", uid: user.uid, greenBadgeUntilEpochMillis: user.greenBadgeUntilEpochMillis)
            Text("@" + user.username).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(1)
            HStack(spacing: RVSpacing.l) {
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { RVStat(value: "\(user.followingCount)", label: featureText("Gefolgt", "Following")) }.buttonStyle(.plain)
                Rectangle().fill(AppColor.separator).frame(width: 0.5, height: 22)
                NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { RVStat(value: "\(user.followerCount)", label: "Follower") }.buttonStyle(.plain)
                Rectangle().fill(AppColor.separator).frame(width: 0.5, height: 22)
                RVStat(value: "\(likeTotal.display(localSum: ownVideos.reduce(0) { $0 + $1.likeCount } + myPosts.reduce(0) { $0 + $1.likeCount }))", label: "Likes")
                if user.uid == OnlinePresenceConfiguration.ownerUID {
                    Rectangle().fill(AppColor.separator).frame(width: 0.5, height: 22)
                    OwnerOnlineStat(uid: user.uid)
                }
            }
            HStack(spacing: RVSpacing.s) {
                Menu {
                    Button { showNameEditor = true } label: { Label(featureText("Anzeigename ändern", "Change display name"), systemImage: "pencil") }
                    Button {
                        usernameDraft = user.username
                        showUsernameEditor = true
                    } label: {
                        Label(canChangeUsername ? featureText("Benutzername ändern", "Change username") : featureText("Benutzername wieder änderbar am ", "Username can change again on ") + usernameChangeDate(user.usernameChangedAtEpochMillis), systemImage: "at")
                    }
                    .disabled(!canChangeUsername)
                    Button { bioDraft = user.bio; showBioEditor = true } label: {
                        Label(user.bio.isEmpty ? featureText("Bio hinzufügen", "Add bio") : featureText("Bio bearbeiten", "Edit bio"), systemImage: "text.alignleft")
                    }
                } label: {
                    Text(featureText("Profil bearbeiten", "Edit profile"))
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                }
                ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/profile/\(user.uid)")!) {
                    Text(featureText("Teilen", "Share"))
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                }
                if user.isPlus {
                    Image(systemName: "sparkles").font(.subheadline.weight(.bold)).foregroundColor(AppColor.onBrand)
                        .frame(width: 40, height: 40)
                        .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                        .accessibilityLabel(Text("Plus"))
                }
            }
            .padding(.horizontal, RVSpacing.xl)
            if !user.bio.isEmpty { ProfileBio(text: user.bio).multilineTextAlignment(.center).padding(.horizontal, RVSpacing.xl) }
            CommunityBadgeRow(badges: user.profileBadges)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, RVSpacing.s)
        .padding(.bottom, RVSpacing.l)
        .rvAppear()
        .navigationDestination(isPresented: $showNameEditor) { CommunityToolsView(mode: "name", user: user) }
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
