import SwiftUI
import PhotosUI
import FirebaseFunctions

/// Eigenes Profil im Referenzdesign: Kopf mit Name/@-ID/Zahlen, Inhalteraster; alle Einstellungen im ☰-Menü (`ProfileMenuView`).
struct ProfileView: View {
    @EnvironmentObject var auth: AuthViewModel

    @State private var avatarItem: PhotosPickerItem?
    @State private var showBannerStudio = false
    /// Sofort gezeigte neue Bilder, solange bzw. nachdem sie hochgeladen werden.
    @State private var pendingBanner: UIImage?
    @State private var pendingAvatar: UIImage?
    @State private var bannerUpload: Task<Void, Never>?
    @State private var avatarUpload: Task<Void, Never>?
    @State private var showAvatarActions = false
    @State private var showAvatarPicker = false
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
    @State private var showColorWorld = false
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
    private static var topInset: CGFloat { DeviceSafeArea.top }

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                if let user = auth.currentUser {
                    ScrollView {
                        VStack(spacing: 0) {
                            // Der Banner ist Teil des Scroll-Inhalts: Startposition unter der Dynamic Island,
                            // beim Hochwischen verschwindet er wie bei jedem anderen Profil.
                            banner(user)
                                .frame(height: user.bannerUrl == nil && pendingBanner == nil ? 110 + Self.topInset : 150 + Self.topInset)
                                .ignoresSafeArea(edges: .top)
                            header(user)
                            ProfileQuickLinks(user: user, onBanner: { showBannerStudio = true }) { workshopSection = .garage; showWorkshop = true }
                            RiderLevelRow(uid: user.uid)
                            ProfileInsightsRow(videos: ownVideos)
                            if FeatureSwitch.advent { AdventProfileCard { showAdvent = true } }
                            ProfileMediaGrid(videos:ownVideos,posts:myPosts,own:true,onToggleSpotlight:toggleSpotlight)
                        }
                    }
                    .ignoresSafeArea(edges: .top)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/profile/\(user.uid)")!) {
                                Image(systemName: "square.and.arrow.up").foregroundColor(AppColor.textPrimary)
                            }
                            .accessibilityLabel(featureText("Profil teilen", "Share profile"))
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            NavigationLink { ProfileMenuView() } label: {
                                Image(systemName: "line.3.horizontal").foregroundColor(AppColor.textPrimary)
                            }
                            .accessibilityLabel(featureText("Menü", "Menu"))
                        }
                    }
                    // Ohne diesen Schalter zeichnet das System eine undurchsichtige Navigationsleiste
                    // hinter Teilen/Menü – das Banner begann dann sichtbar erst darunter (schwarzer
                    // Balken ganz oben). Durchsichtig wie bei fremden Profilen (UserProfileView).
                    .toolbarBackground(.hidden, for: .navigationBar)
                    .task(id: user.uid) { await likeTotal.load(uid: user.uid) }
                    .task(id: user.uid) {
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
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showAdvent) { AdventView() }
            .navigationDestination(isPresented: $showWorkshop) { WorkshopView(section: workshopSection) }
            .navigationDestination(isPresented: $showColorWorld) { ColorWorldView() }
            .onAppear { consumeAdventRequest(); consumeWorkshopRequest(); if router.reopenColorWorld { router.reopenColorWorld = false; showColorWorld = true } }
            .onChange(of: router.pendingWorkshop) { _ in consumeWorkshopRequest() }
            .onChange(of: router.rootRequest) { _ in showWorkshop = false; showAdvent = false }
            .onChange(of: router.pendingAdvent) { _ in consumeAdventRequest() }
        }
        .toast($auth.toastMessage, isError: true)
        .onChange(of: avatarItem) { item in
            Task { await uploadAvatar(item) }
        }
        .sheet(isPresented: $showBannerStudio) {
            BannerStudioView(hasBanner: auth.currentUser?.bannerUrl != nil || pendingBanner != nil,
                             onApply: applyBanner, onRemove: removeBanner)
        }
        .confirmationDialog(featureText("Profilbild", "Profile picture"), isPresented: $showAvatarActions, titleVisibility: .visible) {
            Button(featureText("Neues Foto wählen", "Choose new photo")) { showAvatarPicker = true }
            if auth.currentUser?.avatarUrl != nil {
                Button(featureText("Profilbild entfernen", "Remove profile picture"), role: .destructive) { pendingAvatar = nil; Task { await auth.removeAvatar() } }
            }
        }
        .photosPicker(isPresented: $showAvatarPicker, selection: $avatarItem, matching: .images)
        .fullScreenCover(isPresented: Binding(get: { cropImage != nil }, set: { if !$0 { cropImage = nil } })) {
            if let image = cropImage {
                AvatarCropView(image: image, onCancel: { cropImage = nil }) { cropped in
                    cropImage = nil
                    applyAvatar(cropped)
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

    /// Profilbanner (wie TikTok/Instagram) – tippen öffnet ein Menü (neues Banner wählen / entfernen)
    /// statt direkt den Fotoauswähler zu öffnen oder einen kleinen, schwer zu findenden "..."-Knopf zu brauchen.
    private func banner(_ user: User) -> some View {
        Button { showBannerStudio = true } label: {
            Group {
                if let pendingBanner {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 150 + Self.topInset)
                        .overlay { Image(uiImage: pendingBanner).resizable().scaledToFill() }
                        .clipped()
                        .contentShape(Rectangle())
                } else if let url = user.bannerUrl, let imageUrl = URL(string: url) {
                    RVBannerImage(url: imageUrl, height: 150 + Self.topInset)
                } else {
                    RVBannerPlaceholder(height: 110 + Self.topInset)
                }
            }
        }
        .buttonStyle(.plain)
        .rvBannerFade()
        .accessibilityLabel(featureText("Profilbanner ändern", "Change profile banner"))
    }

    /// V15-Profilkopf: Bild links, „Profil bearbeiten“ + „Teilen“ rechts daneben, darunter Name, Bio und die Zahlenleiste.
    /// Alle bisherigen Bearbeitungswege (Anzeigename, Benutzername, Bio, Profilbild) bleiben – gebündelt hinter „Profil bearbeiten“.
    private func header(_ user: User) -> some View {
        let canChangeUsername = user.usernameChangedAtEpochMillis.map {
            $0 <= 0 || Date().timeIntervalSince1970 * 1000 >= Double($0 + usernameChangeCooldownMillis)
        } ?? true
        return VStack(alignment: .leading, spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                HStack(alignment: .center, spacing: RVSpacing.m) {
                    // Tippen auf das Profilbild öffnet ein Menü (neues Foto wählen / entfernen) statt direkt den
                    // Fotoauswähler zu öffnen oder einen kleinen, schwer zu findenden "..."-Knopf zu brauchen.
                    Button { showAvatarActions = true } label: {
                        AuthorAvatar(avatarUrl: user.avatarUrl, username: user.username, size: 84)
                            .overlay {
                                if let pendingAvatar { Image(uiImage: pendingAvatar).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(Circle()).allowsHitTesting(false) }
                            }
                            .overlay(Circle().stroke(AppColor.background, lineWidth: 2))
                            .overlay { AvatarEffectOverlay(uid: user.uid, size: 84) }
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil").font(.caption.weight(.heavy)).foregroundColor(AppColor.onBrand)
                                    .frame(width: 26, height: 26).background(AppColor.pulse, in: Circle())
                                    .overlay(Circle().stroke(AppColor.background, lineWidth: 2))
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(featureText("Profilbild ändern", "Change profile picture"))
                    Spacer(minLength: 0)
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
                                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, RVSpacing.m).padding(.vertical, 9)
                                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                        }
                        ShareLink(item: URL(string: "https://cellystudio.de/rideverse/share/profile/\(user.uid)")!) {
                            Text(featureText("Teilen", "Share"))
                                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, RVSpacing.m).padding(.vertical, 9)
                                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    UsernameLabel(username: user.username, isVerified: user.isVerified, font: RVType.person, color: AppColor.textPrimary, prefix: "", uid: user.uid, greenBadgeUntilEpochMillis: user.greenBadgeUntilEpochMillis)
                    Text("@" + user.username).font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                if !user.bio.isEmpty { ProfileBio(text: user.bio) }
                RVStatStrip {
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Gefolgt") } label: { RVStat(value: "\(user.followingCount)", label: featureText("Gefolgt", "Following")) }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    NavigationLink { FollowListView(ownerUid: user.uid, kind: "Follower") } label: { RVStat(value: "\(user.followerCount)", label: "Follower") }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    RVStat(value: "\(likeTotal.display(localSum: ownVideos.reduce(0) { $0 + $1.likeCount } + myPosts.reduce(0) { $0 + $1.likeCount }))", label: "Likes").frame(maxWidth: .infinity)
                    if user.uid == OnlinePresenceConfiguration.ownerUID {
                        OwnerOnlineStat(uid: user.uid).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, RVSpacing.l)
            CommunityBadgeRow(badges: user.profileBadges)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    /// Neues Banner sofort zeigen, Upload im Hintergrund (nacheinander, damit die letzte Wahl gewinnt).
    private func applyBanner(_ image: UIImage) {
        guard let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 1600) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        pendingBanner = image
        RVHaptic.light()
        let previous = bannerUpload
        bannerUpload = Task { @MainActor in
            await previous?.value
            let saved = await auth.updateBanner(jpegData: jpeg)
            if !saved && pendingBanner === image { pendingBanner = nil }
        }
    }

    private func removeBanner() {
        pendingBanner = nil
        let previous = bannerUpload
        bannerUpload = Task { @MainActor in
            await previous?.value
            pendingBanner = nil
            await auth.removeBanner()
        }
    }

    private func applyAvatar(_ image: UIImage) {
        guard let jpeg = CreatePostSheet.downscaledJPEG(image, maxDimension: 800) else {
            auth.toastMessage = NSLocalizedString("Das Bild konnte nicht geladen werden.", comment: "")
            return
        }
        pendingAvatar = image
        RVHaptic.light()
        let previous = avatarUpload
        avatarUpload = Task { @MainActor in
            await previous?.value
            let saved = await auth.updateAvatar(jpegData: jpeg)
            if !saved && pendingAvatar === image { pendingAvatar = nil }
        }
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
        // Sofort anheften, bei einem Fehler wieder zurück.
        setSpotlight(isVideo, id, turningOn)
        RVHaptic.light()
        Task {
            do {
                if isVideo {
                    try await feedRepo.setShortSpotlight(shortId: id, spotlight: turningOn)
                } else {
                    try await feedRepo.setPostSpotlight(postId: id, spotlight: turningOn)
                }
            } catch {
                setSpotlight(isVideo, id, !turningOn)
                auth.toastMessage = error.localizedDescription
            }
        }
    }

    private func setSpotlight(_ isVideo: Bool, _ id: String, _ value: Bool) {
        if isVideo {
            if let index = myVideos.firstIndex(where: { $0.id == id }) { myVideos[index].isSpotlight = value }
        } else if let index = myPosts.firstIndex(where: { $0.id == id }) {
            myPosts[index].isSpotlight = value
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
