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
    /// Höhe der Tab-Leiste (nur der Feed läuft darunter weiter; Beitragsliste und Unterseiten enden darüber).
    @Environment(\.rvTabBarHeight) private var tabBarHeight

    /// Wird aufgerufen, wenn der Nutzer auf sein EIGENES Profil tippt (-> Profil-Tab).
    var onOpenOwnProfile: () -> Void = {}
    /// Postfach oben rechts (seit die untere Leiste „Karte“ hat).
    var onOpenInbox: () -> Void = {}
    @StateObject private var chatBadge = ChatBadgeViewModel()
    @ObservedObject private var storySeen = StorySeenStore.shared
    var isActive: Bool = true

    @State private var tab: FeedTab = .shorts
    @State private var headerHeight: CGFloat = 0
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
            .fullScreenCover(isPresented: $showSearch) {
                FeedSearchView(suggestions: searchSuggestions, loaded: vm.items.filter { vm.isVisible($0) }, onUser: { uid in openUid = uid }, onItem: { item in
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
                        .padding(.bottom, tabBarHeight)
                }
            }
        }
        .task {
            vm.tracksVisits=true
            if let user {weeklyTopSeen=WeeklyTopMemory(uid:user.uid).openedToday;await vm.load(user:user);if vm.videos.isEmpty {StartupReadiness.shared.ready=true};if contentLinks.request>0 {await openContentLink()}}
        }
        .onAppear {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}
        .onChange(of:isActive){active in if active {Task{await vm.refreshSocial();if vm.followingOnly {await vm.refreshFollowing()}}}}
        .onChange(of:contentLinks.request){_ in Task {await openContentLink()}}
        .onChange(of: scenePhase) { phase in if phase == .active { refreshIfStale() } }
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
                    tab = .shorts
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
            if vm.commentsItem == nil, let first = vm.videos.first { vm.searchFocusId = first.id }
        }
    }

    private func openNews(_ news: WelcomeBack) {
        vm.welcomeBack = nil
        vm.followingOnly = false
        tab = news.videos > 0 ? .shorts : .feed
        if let id = news.firstVideoId { vm.searchFocusId = id }
    }

    private func consumeUploadResult() {
        switch vm.uploadState {
        case .success:
            if vm.lastUploadWasSponsored {
                uploadBanner = featureText("Sponsor-Video hochgeladen – es wird jetzt geprüft.", "Sponsor video uploaded – it is now being reviewed.")
            } else {
                uploadBanner = vm.lastUploadWasVideo ? NSLocalizedString("upload_accepted", comment: "Upload completion") : "Veröffentlicht!"
            }
            vm.resetUploadState()
        case .failure(let message):
            vm.errorToast = "Fehlgeschlagen: \(message)"
            vm.resetUploadState()
        default:
            break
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
                    ShortsPagerView(items: vm.videos, user: user, vm: vm, isFeedActive: isActive && !showSearch && !showCreate, onAuthorTap: openAuthor)
                }
            } else {
                if let error=vm.postsLoadError,vm.posts.isEmpty {ErrorStateView(message:error){Task{await vm.load(user:user)}}}
                else if vm.posts.isEmpty {
                    EmptyStateView(message: "Noch keine Beiträge im Feed. Poste z.B. ein Bild oder einen Text – etwa für ein Treffen.", systemImage: "text.bubble")
                } else {
                    PostListView(items: vm.posts, user: user, vm: vm, topInset: 0, onAuthorTap: openAuthor)
                        .padding(.bottom, tabBarHeight)
                }
            }
        }
    }

    // MARK: - Kopfleiste

    /// Textfarbe der Kopfleiste: über Videos immer hell, in der Beitragsliste folgt sie Hell/Dunkel.
    private var headerInk: Color { tab == .feed ? AppColor.textPrimary : Color.white }

    private var header: some View {
        VStack(spacing:10) {
            HStack(spacing:RVSpacing.l) {
                headerTab(featureText("Für dich","For you"), id: "forYou", selected: tab == .shorts && !vm.followingOnly) {tab = .shorts;vm.followingOnly=false}
                headerTab(featureText("Gefolgt","Following"), id: "following", selected: tab == .shorts && vm.followingOnly) {tab = .shorts;vm.followingOnly=true;Task {await vm.refreshFollowing()}}
                headerTab(featureText("Beiträge","Posts"), id: "posts", selected: tab == .feed) {tab = .feed;vm.followingOnly=false}
                Spacer(minLength:0)
                HStack(spacing:RVSpacing.xs) {
                    Button {showSearch=true} label: {Image(systemName:"magnifyingglass").font(.title3).frame(width:34,height:40)}.accessibilityLabel(featureText("Suchen","Search"))
                    Button { onOpenInbox() } label: {
                        Image(systemName:"bubble.left").font(.title3).frame(width:34,height:40)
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
                // Nur der Strich gleitet; die Videoliste darunter wechselt ohne Animation.
                .animation(reduceMotion ? nil : RVMotion.settle, value: vm.followingOnly)
                .animation(reduceMotion ? nil : RVMotion.settle, value: tab)
            HStack(spacing:RVSpacing.s) {
                Menu {
                    Button(VehicleCategory.allVehiclesLabel) {vm.selectCategory(nil)}
                    vehicleCategoryMenuGroups { vm.selectCategory($0) }
                } label: {HStack(spacing:5) {Text(vm.selectedCategory?.localizedLabel ?? VehicleCategory.allVehiclesLabel);Image(systemName:"chevron.down").font(.system(size:9,weight:.bold))}.font(.caption.weight(.semibold)).padding(.horizontal,12).padding(.vertical,8).background(headerInk.opacity(0.1),in:Capsule())}
                weeklyTopButton
                // Sponsoren-Showcase: freigegebene Werbevideos, immer als „Gesponsert“ gekennzeichnet.
                Button { showShowcase = true } label: {
                    Image(systemName: "megaphone").font(.caption.weight(.semibold)).frame(width: 32, height: 32).background(headerInk.opacity(0.1), in: Circle())
                }.buttonStyle(RVPressStyle(scale: 0.9)).accessibilityLabel(featureText("Showcase", "Showcase"))
                // Neues Design: Erstellen läuft nur noch über das große „+“ der Tab-Leiste; Glocke und Plus-Hinweis entfallen.
                Spacer(minLength: 0)
            }.foregroundColor(headerInk).lineLimit(1)
                .opacity(tab == .shorts && vm.feedChromeQuiet ? 0.5 : 1)
                .animation(.easeInOut(duration: 0.25), value: vm.feedChromeQuiet)
        }.padding(.horizontal,16).padding(.top,4).padding(.bottom,6)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(GeometryReader {proxy in Color.clear.preference(key:HeaderHeightKey.self,value:proxy.size.height)})
        .onPreferenceChange(HeaderHeightKey.self) {headerHeight=$0}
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
                    tab = .shorts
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

