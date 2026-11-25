import SwiftUI

private struct HeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

enum FeedTab {
    case shorts
    case feed
}

/// Feed-Tab: oben Shorts/Feed-Umschalter, Fahrzeug-Filter und Benachrichtigungsleiste; darunter
/// entweder der Vollbild-Shorts-Pager oder die Beitragsliste.
struct FeedView: View {
    @EnvironmentObject var auth: AuthViewModel
    @ObservedObject private var contentLinks=ContentLinkRouter.shared
    @StateObject private var vm = FeedViewModel()
    @StateObject private var stories = StoryStore()

    /// Wird aufgerufen, wenn der Nutzer auf sein EIGENES Profil tippt (-> Profil-Tab).
    var onOpenOwnProfile: () -> Void = {}
    var isActive: Bool = true

    @State private var tab: FeedTab = .shorts
    @State private var headerHeight: CGFloat = 0
    @State private var chatUid:String?
    @State private var openUid: String?
    @State private var showStory = false
    @State private var showSearch = false
    @State private var showCreate = false
    @ObservedObject private var createRequest = CreateRequest.shared
    @State private var uploadBanner: String?

    private var user: User? { auth.currentUser }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                // V2: Videos auf Schwarz; die Beitragsliste lässt den leuchtenden Hintergrund durch die Glas-Karten scheinen.
                Group { if tab == .shorts { Color.black } else { RVBackdrop() } }.ignoresSafeArea()
                if tab == .feed {
                    // Feed-Tab: Kopfleiste und Liste untereinander (nichts überlagert sich), damit der
                    // Name, "Folgen" und das Menü jedes Beitrags immer sichtbar sind.
                    VStack(spacing: 0) {
                        header
                        content
                    }
                } else {
                    // Shorts: Vollbild-Video, Kopfleiste liegt darüber. Über Videos immer dunkle Darstellung (wie TikTok),
                    // unabhängig von Hell/Dunkel – Texte bleiben lesbar.
                    Group {
                        content
                        header
                    }
                    .environment(\.colorScheme, .dark)
                }
                uploadOverlay
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSearch) {
                FeedSearchView(onUser: { uid in openUid = uid }, onItem: { item in
                    vm.includeSearchItem(item)
                    tab = item.isVideo ? .shorts : .feed
                })
            }
            .navigationDestination(isPresented:Binding(get:{chatUid != nil},set:{if !$0 {chatUid=nil}})){if let uid=chatUid {ChatView(otherUid:uid)}}
            .navigationDestination(isPresented: Binding(
                get: { openUid != nil },
                set: { if !$0 { openUid = nil } }
            )) {
                if let uid = openUid {
                    UserProfileView(uid: uid)
                }
            }
        }
        .task {
            if let user {await vm.load(user:user);if vm.videos.isEmpty {StartupReadiness.shared.ready=true};if contentLinks.request>0 {await openContentLink()}}
        }
        .onAppear {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}
        .onChange(of:isActive){active in if active {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}}
        .onChange(of:contentLinks.request){_ in Task {await openContentLink()}}
        .sheet(item: $vm.commentsItem) { item in
            if let user {
                CommentsSheet(item: item, user: user, vm: vm, onAuthorTap: { uid in
                    vm.closeComments()
                    openAuthor(uid)
                })
            }
        }
        // Mittel-„+“ der Tab-Leiste: Anfrage verbrauchen und den Erstellen-Dialog öffnen (auch beim ersten Aufbau des Feeds).
        .onChange(of: createRequest.pending) { pending in if pending { createRequest.pending = false; showCreate = true } }
        .onAppear { if createRequest.pending { createRequest.pending = false; showCreate = true } }
        .fullScreenCover(isPresented: $showCreate) {
            if let user {
                CreatePostSheet(vm: vm, defaultCategory: user.vehicleCategories.first ?? .eScooter)
            }
        }
        .toast($vm.toast)
        .toast($vm.errorToast, isError: true)
        .onChange(of: vm.uploadState) { state in
            switch state {
            case .success:
                uploadBanner = vm.lastUploadWasVideo ? NSLocalizedString("upload_accepted", comment: "Upload completion") : "Veröffentlicht!"
                vm.resetUploadState()
            case .failure(let message):
                vm.errorToast = "Fehlgeschlagen: \(message)"
                vm.resetUploadState()
            default:
                break
            }
        }
    }

    private func openContentLink() async {
        guard user != nil else{return}
        if contentLinks.kind=="profile" {openUid=contentLinks.id;return}
        if contentLinks.kind=="chat" {chatUid=contentLinks.id;return}
        do {if let item=try await contentLinks.fetch(){vm.includeSearchItem(item);tab=item.isVideo ? .shorts:.feed}else{vm.errorToast=featureText("Dieser Inhalt ist nicht mehr verfügbar.","This content is no longer available.")}}
        catch {vm.errorToast=featureText("Der Inhalt konnte nicht geladen werden. Prüfe deine Verbindung.","Could not load the content. Check your connection.")}
    }
    private func openAuthor(_ uid: String) {
        if uid == user?.uid {
            onOpenOwnProfile()
        } else {
            openUid = uid
        }
    }

    // MARK: - Inhalt

    @ViewBuilder
    private var content: some View {
        contentBody
            // Freiwilliges Belohnungs-Angebot alle 10 Videos: gegen eine kurze Werbung 5 weitere Videos.
            .alert(featureText("5 weitere Videos?", "5 more videos?"), isPresented: $vm.rewardNudgeDue) {
                Button(featureText("Ja, ansehen", "Yes, watch")) { if let user { Task { await vm.watchAdForMoreViews(user: user) } } }
                Button(featureText("Später", "Later"), role: .cancel) { }
            } message: {
                Text(featureText("Sieh dir eine kurze Werbung an und schau 5 weitere Videos. Freiwillig.", "Watch a short ad and get 5 more videos. Optional."))
            }
    }

    @ViewBuilder
    private var contentBody: some View {
        if let user {
            if vm.isLoading && vm.items.isEmpty {
                ContentLoadingView()
            } else if let error = vm.loadError, vm.items.isEmpty {
                ErrorStateView(message: error) {
                    Task { await vm.load(user: user) }
                }
            } else if tab == .shorts {
                if vm.followingOnly && vm.followingLoading && vm.videos.isEmpty {ProgressView().tint(AppColor.accent).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else if vm.followingOnly,let error=vm.followingLoadError {ErrorStateView(message:error){Task{await vm.refreshFollowing()}}}
                else if !vm.followingOnly,let error=vm.videosLoadError,vm.videos.isEmpty {ErrorStateView(message:error){Task{await vm.load(user:user)}}}
                else if vm.viewLimitReached {
                    ViewLimitBlocker(remainingSeconds: vm.viewLimitSecondsRemaining, onOpenProfile: onOpenOwnProfile,
                                     onWatchAd: AdConfig.feedAdsEnabled && !user.isPlus ? { Task { await vm.watchAdForMoreViews(user: user) } } : nil)
                } else if vm.videos.isEmpty {
                    EmptyStateView(message:vm.followingOnly ? featureText(vm.followingUids.isEmpty ? "Du folgst noch keinem Profil. Folge Personen, deren Videos du hier sehen möchtest.":"Deine gefolgten Profile haben hier noch keine passenden Videos.",vm.followingUids.isEmpty ? "You are not following anyone yet. Follow profiles to see their videos here.":"Your followed profiles have no matching videos here yet."):featureText("Noch keine Videos in dieser Kategorie.","No videos in this category yet."),systemImage:"video")
                } else {
                    ShortsPagerView(items: vm.videos, user: user, vm: vm, isFeedActive: isActive && !showSearch && !showStory, onAuthorTap: openAuthor)
                }
            } else {
                if let error=vm.postsLoadError,vm.posts.isEmpty {ErrorStateView(message:error){Task{await vm.load(user:user)}}}
                else if vm.posts.isEmpty {
                    EmptyStateView(message: "Noch keine Beiträge im Feed. Poste z.B. ein Bild oder einen Text – etwa für ein Treffen.", systemImage: "text.bubble")
                } else {
                    PostListView(items: vm.posts, user: user, vm: vm, topInset: 0, onAuthorTap: openAuthor)
                }
            }
        }
    }

    // MARK: - Kopfleiste

    /// Textfarbe der Kopfleiste: über Videos immer hell, in der Beitragsliste folgt sie Hell/Dunkel.
    private var headerInk: Color { tab == .feed ? AppColor.textPrimary : Color.white }

    private var header: some View {
        VStack(spacing:10) {
            HStack(spacing:10) {
                Button {tab = .shorts;vm.followingOnly=false} label: {Text(featureText("Für dich","For you")).font(.headline).foregroundColor(tab == .shorts && !vm.followingOnly ? headerInk : headerInk.opacity(0.55))}.buttonStyle(.plain)
                Button {tab = .shorts;vm.followingOnly=true;Task {await vm.refreshFollowing()}} label:{Text(featureText("Gefolgt","Following")).font(.headline).foregroundColor(vm.followingOnly && tab == .shorts ? headerInk:headerInk.opacity(0.55))}.buttonStyle(.plain)
                Button {tab = .feed;vm.followingOnly=false} label: {Text(featureText("Beiträge","Posts")).font(.headline).foregroundColor(tab == .feed ? headerInk : headerInk.opacity(0.55))}.buttonStyle(.plain)
                Spacer(minLength:0)
                Button {showSearch=true} label: {Image(systemName:"magnifyingglass").font(.title3).frame(width:34,height:40)}.accessibilityLabel(featureText("Suchen","Search"))
                ChatEntryButton(onVideo:tab == .shorts)
            }.foregroundColor(headerInk).lineLimit(1).minimumScaleFactor(0.75)
            HStack {
                Menu {
                    Button(VehicleCategory.allVehiclesLabel) {vm.selectCategory(nil)}
                    ForEach(VehicleCategory.allCases) {category in Button(category.localizedLabel) {vm.selectCategory(category)}}
                } label: {HStack(spacing:5) {Text(vm.selectedCategory?.localizedLabel ?? VehicleCategory.allVehiclesLabel);Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))}.font(.caption.weight(.semibold)).padding(.horizontal,12).padding(.vertical,8).background(headerInk.opacity(0.1),in:Capsule())}
                Spacer()
                Text(vm.viewAllowanceLabel).font(.caption2).foregroundColor(AppColor.textSecondary)
                Button {showCreate=true} label:{Image(systemName:"plus").font(.title3).frame(minWidth:44,minHeight:44)}.accessibilityLabel(featureText("Beitrag erstellen · Video, Bild oder Text","Create post · video, image or text"))
                if vm.activity.total>0 {
                    Menu {
                        Text(vm.activity.label)
                        Button(featureText("Als gelesen markieren","Mark as read")) {if let user {vm.markActivitySeen(user:user)}}
                    } label: {Label(String(vm.activity.total),systemImage:"bell.badge").font(.caption.weight(.semibold)).padding(8)}
                }
            }.foregroundColor(headerInk)
                // Rechts bleibt Platz für „Deine Story“, die über der Kopfleiste schwebt.
                .padding(.trailing,72)
                .opacity(tab == .shorts && vm.feedChromeQuiet ? 0.5 : 1)
                .animation(.easeInOut(duration: 0.25), value: vm.feedChromeQuiet)
            if let user { StoryRail(uid: user.uid, isShowing: $showStory, store: stories).id(user.uid) }
            // Im Beitrags-Reiter liegt die Liste direkt unter der Kopfleiste: Platz für den Story-Knopf lassen.
            if tab == .feed { Color.clear.frame(height:28) }
        }.padding(.horizontal,16).padding(.top,4).padding(.bottom,6)
        .frame(maxWidth:.infinity,alignment:.leading)
        // „Deine Story“ sitzt oben rechts unter dem Senden-Knopf (Fahrzeug-Auswahl links bleibt unverändert).
        .overlay(alignment:.topTrailing) {
            if user != nil { OwnStoryButton(store: stories).padding(.top,50).padding(.trailing,12) }
        }
        .background(GeometryReader {proxy in Color.clear.preference(key:HeaderHeightKey.self,value:proxy.size.height)})
        .onPreferenceChange(HeaderHeightKey.self) {headerHeight=$0}
    }

    // MARK: - Upload-Rückmeldung

    @ViewBuilder
    private var uploadOverlay: some View {
        VStack {
            Spacer().frame(height: headerHeight + 8)
            if let banner = uploadBanner {
                Text(banner)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.75))
                    .clipShape(Capsule())
                    .task {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        uploadBanner = nil
                    }
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

private struct ViewLimitBlocker: View {
    let remainingSeconds: Int
    let onOpenProfile: () -> Void
    /// Freiwillig: Werbung ansehen und 5 weitere Videos freischalten (nur Android-gleiches Verhalten, nicht Plus).
    var onWatchAd: (() -> Void)?

    private var countdown: String {
        let minutes = remainingSeconds / 60
        let seconds = remainingSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 36))
                .foregroundColor(AppColor.textSecondary)
            Text("Anschau-Limit erreicht")
                .font(.headline)
                .foregroundColor(.white)
            Text(String(format: NSLocalizedString("ios_feed_view_limit_message_format", comment: "Shorts viewing limit with remaining time"), countdown))
                .font(.subheadline)
                .foregroundColor(AppColor.textSecondary)
                .multilineTextAlignment(.center)
            if let onWatchAd {
                Button(action: onWatchAd) {
                    Label(featureText("Werbung ansehen · 5 weitere Videos", "Watch an ad · 5 more videos"), systemImage: "play.rectangle.fill")
                        .font(.headline)
                        .foregroundColor(AppColor.onBrand)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(AppColor.brandGradient, in: Capsule())
                }
                .padding(.top, 4)
            }
            Button("Zum Profil", action: onOpenProfile)
                .font(onWatchAd == nil ? .headline : .subheadline.weight(.semibold))
                .foregroundColor(onWatchAd == nil ? AppColor.onBrand : AppColor.accent)
                .padding(.horizontal, onWatchAd == nil ? 24 : 0)
                .padding(.vertical, onWatchAd == nil ? 12 : 6)
                .background(onWatchAd == nil ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(Color.clear), in: Capsule())
                .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Bausteine der Kopfleiste

private struct FeedModeToggle: View {
    @Binding var selected: FeedTab

    var body: some View {
        HStack(spacing: 0) {
            segment("Shorts", tab: .shorts)
            segment("Feed", tab: .feed)
        }
        .padding(4)
        .background(Color.black.opacity(0.45))
        .clipShape(Capsule())
    }

    private func segment(_ title: String, tab: FeedTab) -> some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .lineLimit(1)
            .foregroundColor(selected == tab ? AppColor.onBrand : .white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(selected == tab ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(Color.clear))
            .clipShape(Capsule())
            .contentShape(Capsule())
            .onTapGesture { withAnimation(RVMotion.settle) { selected = tab } }
    }
}

private struct ActivityStrip: View {
    let summary: ActivitySummary
    let onTap: () -> Void

    var body: some View {
        let hasNew = summary.total > 0
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: hasNew ? "bell.fill" : "bell")
                    .font(.system(size: 12, weight: .bold))
                Text(summary.label)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
            .foregroundColor(hasNew ? AppColor.onBrand : Color.white.opacity(0.8))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(hasNew ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(Color.black.opacity(0.45)))
            .clipShape(Capsule())
        }
        .disabled(!hasNew)
    }
}
