import SwiftUI

/// Feed-Tab: oben „Für dich“/„Gefolgt“/„Beiträge“ und Fahrzeug-Filter, darunter der Vollbild-Pager mit Videos (sehr selten ein Bild)
/// oder die Beitragsliste.
struct FeedView: View {
    @EnvironmentObject var auth: AuthViewModel
    @ObservedObject private var contentLinks=ContentLinkRouter.shared
    @StateObject private var vm = FeedViewModel()
    /// Höhe der Tab-Leiste (nur der Videofeed läuft darunter weiter; Beitragsliste und Unterseiten enden darüber).
    @Environment(\.rvTabBarHeight) private var tabBarHeight

    /// Wird aufgerufen, wenn der Nutzer auf sein EIGENES Profil tippt (-> Profil-Tab).
    var onOpenOwnProfile: () -> Void = {}
    /// Postfach oben rechts (seit die untere Leiste „Karte“ hat).
    var onOpenInbox: () -> Void = {}
    @StateObject private var chatBadge = ChatBadgeViewModel()
    @StateObject private var feedAds = FeedAdCoordinator(.videos)
    @StateObject private var postAds = FeedAdCoordinator(.posts)
    @ObservedObject private var storySeen = StorySeenStore.shared
    var isActive: Bool = true

    /// Höhe bei normaler Schriftgröße, bis die echte gemessen ist (Reiter, Filterzeile und Abstände).
    private static let standardHeaderHeight: CGFloat = 92
    @State private var headerHeight: CGFloat = FeedView.standardHeaderHeight
    @State private var chatUid:String?
    @State private var openUid: String?
    /// Vorschläge für die Suche: die häufigsten Hashtags der geladenen Videos.
    private var searchSuggestions: [String] {
        var count: [String: Int] = [:]
        for case .video(let video) in vm.items {
            for tag in video.hashtags where tag.count >= 2 { count[tag.lowercased(), default: 0] += 1 }
        }
        return Array(count.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(6).map(\.key))
    }
    @State private var showSearch = false
    @State private var showCreate = false
    @State private var showShowcase = false
    @State private var showWeeklyTop = false
    /// Erst nach dem Schließen der Bestenliste öffnen; zwei Blätter gleichzeitig zeigt iOS nicht an.
    @State private var createAfterWeeklyTop = false
    @State private var weeklyTopSeen = true
    @Namespace private var headerTabs
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nach so langer Pause lädt der Feed beim Zurückkommen neu.
    private static let staleSeconds: TimeInterval = 30 * 60
    @ObservedObject private var createRequest = CreateRequest.shared
    /// Offenes Funk-Fenster (Tipp auf die Mitteilung) liegt über dem Feed: Video und Ton halten so lange an.
    @ObservedObject private var voiceCall = GroupVoiceCallRouter.shared
    @ObservedObject private var overlay = OverlayState.shared
    @State private var uploadBanner: String?
    /// Beim Verbrauchen der `createRequest` aus „Diesen Sound verwenden“ übernommen (siehe unten).
    @State private var reuseSoundURL: URL?
    @State private var reuseSoundTitle = ""
    @State private var reuseSoundSourceVideoId: String?
    @State private var reuseSoundSourceUid: String?
    @State private var reuseSoundSourceUsername: String?

    private var user: User? { auth.currentUser }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                backdrop
                if vm.showsPosts {
                    // Kopfleiste und Liste untereinander, damit nichts die Knöpfe eines Beitrags verdeckt.
                    VStack(spacing: 0) {
                        header
                        content
                    }
                } else {
                    // Vollbild-Seiten, die Kopfleiste liegt darüber. Immer dunkle Darstellung (wie TikTok),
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
            .fullScreenCover(isPresented: $showSearch) {
                FeedSearchView(suggestions: searchSuggestions, loaded: vm.items.filter { vm.isShowable($0) }, onUser: { uid in openUid = uid }, onItem: { item in
                    vm.includeSearchItem(item)
                })
            }
            .navigationDestination(isPresented:Binding(get:{chatUid != nil},set:{if !$0 {chatUid=nil}})){if let uid=chatUid {ChatView(otherUid:uid)}}
            .navigationDestination(isPresented: Binding(
                get: { openUid != nil },
                set: { if !$0 { openUid = nil } }
            )) {
                if let uid = openUid {
                    UserProfileView(uid: uid)
                        .padding(.bottom, tabBarHeight)
                }
            }
        }
        .task {
            vm.tracksVisits=true
            if let user {weeklyTopSeen=WeeklyTopMemory(uid:user.uid).openedToday;await vm.load(user:user);if vm.stream.first?.isVideo != true {StartupReadiness.shared.ready=true};if contentLinks.request>0 {await openContentLink()}}
        }
        .onAppear {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}
        .onChange(of:isActive){active in if active {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}}
        .onChange(of:contentLinks.request){_ in Task {await openContentLink()}}
        .onChange(of: scenePhase) { phase in if phase == .active { refreshIfStale() } }
        .onChange(of: user?.vehicleCategories ?? []) { categories in vm.updateOwnVehicles(categories) }
        .sheet(item: $vm.commentsItem) { item in
            if let user {
                CommentsSheet(item: item, user: user, vm: vm, onAuthorTap: { uid in
                    vm.closeComments()
                    openAuthor(uid)
                })
            }
        }
        // Mittel-„+“ der Tab-Leiste: Anfrage verbrauchen und den Erstellen-Dialog öffnen (auch beim ersten Aufbau des Feeds).
        .onChange(of: createRequest.pending) { pending in if pending { consumeCreateRequest() } }
        .onAppear { if createRequest.pending { consumeCreateRequest() } }
        // Der Erstellen-Ablauf zeigt Fortschritt und Fehler selbst; danach meldet der Feed das Ergebnis (Banner bzw. Fehler-Toast).
        .fullScreenCover(isPresented: $showCreate, onDismiss: { consumeUploadResult() }) {
            if let user {
                CreateFlowView(vm: vm, user: user, reuseSoundURL: reuseSoundURL, reuseSoundTitle: reuseSoundTitle,
                    reuseSoundSourceVideoId: reuseSoundSourceVideoId, reuseSoundSourceUid: reuseSoundSourceUid, reuseSoundSourceUsername: reuseSoundSourceUsername)
            }
        }
        .sheet(isPresented: $showShowcase) {
            if let user {
                ShowcaseView(currentUid: user.uid, isAdmin: user.role == .admin, onOpen: { item in
                    vm.includeSearchItem(.video(item.asShort))
                })
            }
        }
        .toast($vm.toast)
        .toast($vm.errorToast, isError: true)
        .onChange(of: vm.uploadState) { _ in
            // Solange der Erstellen-Ablauf offen ist, wertet er den Zustand selbst aus.
            if !showCreate { consumeUploadResult() }
        }
    }

    /// Übernimmt eine anstehende „+“-Anfrage inklusive eines ggf. mitgegebenen wiederverwendeten Sounds (#73)
    /// und leert `createRequest` sofort, damit ein späterer manueller „+“-Tipp nicht denselben Sound wieder aufgreift.
    private func consumeCreateRequest() {
        reuseSoundURL = createRequest.reuseSoundURL
        reuseSoundTitle = createRequest.reuseSoundTitle
        reuseSoundSourceVideoId = createRequest.reuseSoundSourceVideoId
        reuseSoundSourceUid = createRequest.reuseSoundSourceUid
        reuseSoundSourceUsername = createRequest.reuseSoundSourceUsername
        createRequest.reuseSoundURL = nil
        createRequest.reuseSoundTitle = ""
        createRequest.reuseSoundSourceVideoId = nil
        createRequest.reuseSoundSourceUid = nil
        createRequest.reuseSoundSourceUsername = nil
        createRequest.pending = false
        showCreate = true
    }

    /// Nach längerer Pause steht der Feed wieder am Anfang mit neuen Videos – nie mitten beim Schreiben oder Erstellen.
    private func refreshIfStale() {
        guard let user, isActive, !vm.isLoading, !showCreate, !showSearch, !showWeeklyTop, !showShowcase, openUid == nil, chatUid == nil,
              vm.commentsItem == nil, Date().timeIntervalSince(vm.lastLoadAt) > Self.staleSeconds else { return }
        Task {
            await vm.load(user: user)
            if vm.commentsItem == nil, let first = vm.stream.first { vm.searchFocusId = first.id }
        }
    }

    private func openNews(_ news: WelcomeBack) {
        vm.welcomeBack = nil
        vm.openVideos(following: false)
        if let id = news.firstId { vm.focus(id) }
    }

    private func consumeUploadResult() {
        switch vm.uploadState {
        case .success:
            if vm.lastUploadWasSponsored {
                uploadBanner = featureText("Sponsor-Video hochgeladen – es wird jetzt geprüft.", "Sponsor video uploaded – it is now being reviewed.")
            } else {
                uploadBanner = vm.lastUploadWasVideo ? NSLocalizedString("upload_accepted", comment: "Upload completion") : featureText("Veröffentlicht!", "Published!")
            }
            // Beiträge laufen nicht im Videofeed; der eigene neue Beitrag ist dort zu sehen, wo er steht.
            if !vm.lastUploadWasVideo { vm.openPosts() }
            vm.resetUploadState()
        case .failure(let message):
            vm.errorToast = featureText("Fehlgeschlagen: ", "Failed: ") + message
            vm.resetUploadState()
        default:
            break
        }
    }

    private func openContentLink() async {
        guard user != nil else{return}
        if contentLinks.kind=="profile" {openUid=contentLinks.id;return}
        if contentLinks.kind=="chat" {chatUid=contentLinks.id;return}
        do {if let item=try await contentLinks.fetch(){vm.includeSearchItem(item)}else{vm.errorToast=featureText("Dieser Inhalt ist nicht mehr verfügbar.","This content is no longer available.")}}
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
    private var backdrop: some View {
        if vm.showsPosts { RVBackdrop().ignoresSafeArea() } else { Color.black.ignoresSafeArea() }
    }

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
            } else if vm.showsPosts {
                postsBody(user)
            } else {
                let stream = vm.stream
                if vm.followingOnly && vm.followingLoading && stream.isEmpty {ProgressView().tint(AppColor.accent).frame(maxWidth:.infinity,maxHeight:.infinity)}
                else if vm.followingOnly,let error=vm.followingLoadError,stream.isEmpty {ErrorStateView(message:error){Task{await vm.refreshFollowing()}}}
                else if !vm.followingOnly,let error=vm.videosLoadError,stream.isEmpty {ErrorStateView(message:error){Task{await vm.load(user:user)}}}
                else if vm.viewLimitReached {
                    ViewLimitBlocker(remainingSeconds: vm.viewLimitSecondsRemaining, onOpenProfile: onOpenOwnProfile,
                                     onWatchAd: AdConfig.feedAdsEnabled && !user.isPlus ? { Task { await vm.watchAdForMoreViews(user: user) } } : nil)
                } else if stream.isEmpty {
                    EmptyStateView(message:vm.followingOnly ? featureText(vm.followingUids.isEmpty ? "Du folgst noch keinem Profil. Folge Personen, deren Videos du hier sehen möchtest.":"Deine gefolgten Profile haben hier noch nichts Passendes.",vm.followingUids.isEmpty ? "You are not following anyone yet. Follow profiles to see their videos here.":"Your followed profiles have nothing matching here yet."):featureText("Noch nichts in dieser Kategorie.","Nothing in this category yet."),systemImage:"play.square.stack")
                } else {
                    ShortsPagerView(items: stream, user: user, vm: vm, isFeedActive: isActive && !showSearch && !showCreate && !showWeeklyTop && !showShowcase && voiceCall.groupId == nil && openUid == nil && chatUid == nil && !overlay.covered,
                                    ads: feedAds, adTopInset: headerHeight + DeviceSafeArea.top, onAuthorTap: openAuthor)
                }
            }
        }
    }

    @ViewBuilder
    private func postsBody(_ user: User) -> some View {
        let posts = vm.posts
        if !posts.isEmpty {
            PostListView(items: posts, user: user, vm: vm, topInset: 0, ads: postAds, onAuthorTap: openAuthor)
                .padding(.bottom, tabBarHeight)
        } else if let error = vm.postsLoadError {
            ErrorStateView(message: error) { Task { await vm.load(user: user) } }
        } else {
            EmptyStateView(message: featureText("Noch keine Beiträge. Poste ein Bild oder einen Text, zum Beispiel für ein Treffen.", "No posts yet. Share a picture or a text, for example for a meetup."), systemImage: "text.bubble")
        }
    }

    // MARK: - Kopfleiste

    /// Textfarbe der Kopfleiste: über Videos immer hell, in der Beitragsliste folgt sie Hell/Dunkel.
    private var headerInk: Color { vm.showsPosts ? AppColor.textPrimary : AppColor.onMedia }

    private var showsImages: Binding<Bool> {
        Binding(get: { vm.showsImages }, set: { vm.setShowsImages($0) })
    }

    private var vehicleMenu: some View {
        Menu {
            Button(VehicleCategory.allVehiclesLabel) { vm.selectCategory(nil) }
            vehicleCategoryMenuGroups { vm.selectCategory($0) }
            Divider()
            Toggle(featureText("Bilder im Videofeed zeigen", "Show images in the video feed"), isOn: showsImages)
        } label: {
            HStack(spacing: 5) {
                Text(vm.selectedCategory?.localizedLabel ?? VehicleCategory.allVehiclesLabel)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
            .background(headerInk.opacity(0.1), in: Capsule())
            .padding(.vertical, Self.filterTapInset)
            .contentShape(Rectangle())
        }
    }

    /// So weit reicht die Tippfläche der Filterzeile über die sichtbaren Pillen hinaus (oben und unten).
    private static let filterTapInset: CGFloat = 6

    private var header: some View {
        VStack(spacing: 10 - Self.filterTapInset) {
            HStack(spacing:RVSpacing.l) {
                headerTab(featureText("Für dich","For you"), id: "forYou", selected: !vm.showsPosts && !vm.followingOnly) {vm.openVideos(following: false)}
                headerTab(featureText("Gefolgt","Following"), id: "following", selected: !vm.showsPosts && vm.followingOnly) {vm.openVideos(following: true);Task {await vm.refreshFollowing()}}
                headerTab(featureText("Beiträge","Posts"), id: "posts", selected: vm.showsPosts) {vm.openPosts()}
                Spacer(minLength:0)
                HStack(spacing: 0) {
                    Button {showSearch=true} label: {Image(systemName:"magnifyingglass").font(.title3).frame(width:40,height:40)}.accessibilityLabel(featureText("Suchen","Search"))
                    Button { onOpenInbox() } label: {
                        Image(systemName:"bubble.left").font(.title3).frame(width:40,height:40)
                            .overlay(alignment:.topTrailing) {
                                if chatBadge.count + storySeen.unseen > 0 {
                                    Text(chatBadge.count + storySeen.unseen > 9 ? "9+" : "\(chatBadge.count + storySeen.unseen)").font(.caption2.weight(.bold)).foregroundColor(.white)
                                        .padding(.horizontal, RVSpacing.xs).background(AppColor.heart, in: Capsule())
                                        .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .animation(RVMotion.press, value: chatBadge.count + storySeen.unseen)
                    }.accessibilityLabel(featureText("Postfach","Inbox"))
                        .onAppear { chatBadge.start(); Task { await storySeen.refresh() } }
                }
                .buttonStyle(RVPressStyle(scale: 0.85))
            }.foregroundColor(headerInk).lineLimit(1).minimumScaleFactor(0.75)
                // Nur der Strich gleitet; der Pager darunter wechselt ohne Animation.
                .animation(reduceMotion ? nil : RVMotion.settle, value: vm.followingOnly)
                .animation(reduceMotion ? nil : RVMotion.settle, value: vm.showsPosts)
            HStack(spacing:RVSpacing.s) {
                vehicleMenu
                weeklyTopButton
                // Sponsoren-Showcase: freigegebene Werbevideos, immer als „Gesponsert“ gekennzeichnet.
                Button { showShowcase = true } label: {
                    Image(systemName: "megaphone").font(.caption.weight(.semibold)).frame(width: 32, height: 32).background(headerInk.opacity(0.1), in: Circle())
                        .padding(.vertical, Self.filterTapInset)
                }.buttonStyle(RVPressStyle(scale: 0.9)).accessibilityLabel(featureText("Showcase", "Showcase"))
                // Neues Design: Erstellen läuft nur noch über das große „+“ der Tab-Leiste; Glocke und Plus-Hinweis entfallen.
                Spacer(minLength: 0)
            }.foregroundColor(headerInk).lineLimit(1)
                .opacity(!vm.showsPosts && vm.feedChromeQuiet ? 0.5 : 1)
                .animation(.easeInOut(duration: 0.25), value: vm.feedChromeQuiet)
        }.padding(.horizontal,16).padding(.top,4).padding(.bottom, 6 - Self.filterTapInset)
        .frame(maxWidth:.infinity,alignment:.leading)
        // Knapp danebengetippt: Das Video bzw. Bild unter der Kopfleiste darf den Tipp nicht bekommen (Pause, Like).
        .background(Color.clear.contentShape(Rectangle()).onTapGesture {})
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { measureHeader(proxy.size.height) }
                .onChange(of: proxy.size.height) { measureHeader($0) }
        })
    }

    /// Unter der Kopfleiste beginnen Anzeigen und Hinweise; 0 aus einem unfertigen Aufbau zählt nicht.
    private func measureHeader(_ height: CGFloat) {
        if height > 0 { headerHeight = height }
    }

    /// Bestenliste: der Punkt zeigt, dass man sie heute noch nicht angesehen hat.
    private var weeklyTopButton: some View {
        Button { weeklyTopSeen = true; showWeeklyTop = true } label: {
            Label(featureText("Top der Woche", "Top of the week"), systemImage: "trophy.fill")
                .font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                .background(headerInk.opacity(0.1), in: Capsule())
                .overlay(alignment: .topTrailing) {
                    if !weeklyTopSeen { Circle().fill(AppColor.pulse).frame(width: 9, height: 9) }
                }
                .padding(.vertical, Self.filterTapInset)
        }.buttonStyle(RVPressStyle(scale: 0.94))
        .sheet(isPresented: $showWeeklyTop, onDismiss: {
            guard createAfterWeeklyTop else { return }
            createAfterWeeklyTop = false
            createRequest.pending = true
        }) {
            if let user {
                WeeklyTopView(user: user, vm: vm, onOpen: { video in
                    showWeeklyTop = false
                    vm.includeSearchItem(.video(video))
                }, onCreate: { createAfterWeeklyTop = true })
            }
        }
    }

    /// Reiter mit Strich, der beim Wechsel zum nächsten Reiter gleitet.
    private func headerTab(_ title: String, id: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard !selected else { return }
            action()
        } label: {
            VStack(spacing: RVSpacing.xs) {
                Text(title).font(.headline).foregroundColor(selected ? headerInk : headerInk.opacity(0.55))
                ZStack {
                    Capsule().fill(Color.clear)
                    if selected { Capsule().fill(AppColor.pulse).matchedGeometryEffect(id: "headerTab", in: headerTabs) }
                }
                .frame(width: 22, height: 3)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Upload-Rückmeldung

    @ViewBuilder
    private var uploadOverlay: some View {
        VStack {
            Spacer().frame(height: headerHeight + 8)
            if let news = vm.welcomeBack, uploadBanner == nil {
                WelcomeBackPill(news: news, onTap: { openNews(news) }, onDone: { vm.welcomeBack = nil })
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let banner = uploadBanner {
                Label(banner, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.75))
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        uploadBanner = nil
                    }
            }
            Spacer(minLength: 0)
        }
        // Abstandhalter nehmen keine Berührungen an; antippbar ist nur die Begrüßung.
        .animation(RVMotion.settle, value: vm.welcomeBack)
        .animation(RVMotion.settle, value: uploadBanner)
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

