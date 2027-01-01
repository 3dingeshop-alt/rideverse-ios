import SwiftUI

struct ProfileMediaGrid:View {
    let videos:[ShortVideo]
    let posts:[Post]
    var own=false
    var onToggleSpotlight:((String,String)->Void)?=nil
    @State private var visible=30
    /// V3: Reiter wie TikTok – 0 = alle Inhalte, 1 = nur Videos, 2 = nur Beiträge.
    @State private var tab=0
    @Namespace private var tabLine
    private let columns=[GridItem(.flexible(),spacing:2),GridItem(.flexible(),spacing:2),GridItem(.flexible(),spacing:2)]
    var body:some View {
        VStack(spacing:0) {
            // V3-Reiterleiste wie TikTok: drei Symbole, gleitender Unterstrich, feine Trennlinie über die ganze Breite.
            HStack(spacing:0) {
                tabButton(0,"square.grid.3x3","square.grid.3x3.fill",featureText("Alle Inhalte","All content"))
                tabButton(1,"play.rectangle","play.rectangle.fill",featureText("Videos","Videos"))
                tabButton(2,"photo.on.rectangle","photo.fill.on.rectangle.fill",featureText("Beiträge","Posts"))
            }
            .overlay(alignment:.bottom){Rectangle().fill(AppColor.separator).frame(height:0.5)}
            .padding(.bottom,2)
            if contents.isEmpty {empty}
            LazyVGrid(columns:columns,spacing:3) {
                ForEach(Array(contents.prefix(visible)),id:\.stableMediaID) { item in mediaLink(item) }
            }
            if visible < contents.count {Button(featureText("Mehr anzeigen","Show more")){visible+=30}.font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).padding(12)}
        }.foregroundColor(AppColor.textPrimary)
    }
    private func tabButton(_ index:Int,_ icon:String,_ selectedIcon:String,_ label:String)->some View {
        Button {
            withAnimation(RVMotion.settle) { tab=index; visible=30 }
        } label: {
            VStack(spacing:8) {
                Image(systemName: tab==index ? selectedIcon : icon).font(.system(size:17,weight:.semibold))
                    .foregroundColor(tab==index ? AppColor.textPrimary : AppColor.textSecondary)
                ZStack {
                    Color.clear.frame(height:2)
                    if tab==index { Capsule().fill(AppColor.textPrimary).frame(width:40,height:2).matchedGeometryEffect(id:"line",in:tabLine) }
                }
            }
            .frame(maxWidth:.infinity).padding(.top,10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(tab==index ? [.isButton,.isSelected] : .isButton)
    }
    private var contents:[FeedItem] {
        let combined = (tab==2 ? [] : videos.map {FeedItem.video($0)}) + (tab==1 ? [] : posts.map {FeedItem.post($0)})
        // Angeheftete Inhalte zuerst (wie TikTok/Instagram "Spotlight"), sonst neueste zuerst.
        return combined.sorted {a,b in
            if isSpotlight(a) != isSpotlight(b) { return isSpotlight(a) && !isSpotlight(b) }
            return a.createdAtEpochMillis == b.createdAtEpochMillis ? a.stableMediaID < b.stableMediaID : a.createdAtEpochMillis > b.createdAtEpochMillis
        }
    }
    private func isSpotlight(_ item:FeedItem)->Bool {
        switch item { case .video(let v): return v.isSpotlight; case .post(let p): return p.isSpotlight }
    }
    private var spotlightCount:Int { contents.filter { isSpotlight($0) }.count }
    @ViewBuilder private func mediaLink(_ item:FeedItem)->some View {
        switch item {
        case .video(let video):
            spotlightOverlay(kind:"video",id:video.id,isSpotlight:video.isSpotlight) {
                NavigationLink {
                    if own && video.processingStatus != "ready" {OwnVideoDetailView(video:video)} else {ContentDestinationView(item:item)}
                } label:{tile(image:video.thumbnailUrl,title:video.caption,symbol:"play",detail:own && video.processingStatus != "ready" ? NSLocalizedString("upload_state_\(video.processingStatus)",comment:""):"\(video.viewCount)",isVideo:true)}.buttonStyle(RVPressStyle(scale: 0.97))
            }
        case .post(let post):
            spotlightOverlay(kind:"post",id:post.id,isSpotlight:post.isSpotlight) {
                NavigationLink {ContentDestinationView(item:item)} label:{tile(image:post.imageUrl,title:post.text,symbol:"photo.on.rectangle",detail:"\(post.likeCount) ♥")}.buttonStyle(RVPressStyle(scale: 0.97))
            }
        }
    }
    /// Der Spotlight-Stern liegt als eigenständiges Geschwister-Element ÜBER der Kachel, NICHT
    /// verschachtelt im NavigationLink-Button (zwei ineinander verschachtelte Tipp-Ziele wären
    /// in SwiftUI nicht zuverlässig bedienbar).
    @ViewBuilder private func spotlightOverlay<Content:View>(kind:String,id:String,isSpotlight:Bool,@ViewBuilder content:()->Content)->some View {
        ZStack(alignment:.topTrailing) {
            content()
            if let onToggleSpotlight {
                let disabled = !isSpotlight && spotlightCount >= spotlightLimit
                Button {
                    if !disabled { onToggleSpotlight(kind,id) }
                } label: {
                    Image(systemName: isSpotlight ? "star.fill" : "star")
                        .font(.caption.weight(.bold))
                        .foregroundColor(isSpotlight ? AppColor.accent : .white.opacity(disabled ? 0.35 : 0.85))
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.35), in: Circle())
                }
                .padding(6)
            } else if isSpotlight {
                Label(featureText("Angeheftet", "Pinned"), systemImage: "pin.fill")
                    .font(.caption2.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    .padding(RVSpacing.xs).background(AppColor.surface.opacity(0.85), in: Capsule())
                    .padding(RVSpacing.xs).allowsHitTesting(false)
            }
        }
    }
    private var empty:some View {Text(featureText("Hier erscheinen deine Inhalte.","Content appears here.")).font(.subheadline).foregroundColor(AppColor.textSecondary).frame(maxWidth:.infinity,minHeight:130)}
    // Exakt wie Android: jede Kachel bekommt zuerst ein festes 3:4-Rahmenverhältnis.
    // Das Bild darf die Kachel danach nur ausfüllen; seine eigene Größe darf die Grid-Zeile
    // niemals beeinflussen. Das verhindert, dass Kacheln beim Nachladen eines Bildes wachsen.
    private func tile(image:String?,title:String,symbol:String,detail:String,isVideo:Bool = false)->some View {
        // Die Kachelgröße kommt allein von der leeren 3:4-Fläche; Bild, Verlauf und Text liegen als Overlay darauf.
        AppColor.surface
        .aspectRatio(0.75,contentMode:.fit)
        .overlay {
            if let image,let url=URL(string:image) {CachedAsyncImage(url:url,maxPixels:720){phase in
                if let loaded=phase.image {loaded.resizable().scaledToFill()}
                else { placeholder(title,symbol) }
            }}
            else {placeholder(title,symbol)}
        }
        .overlay {LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)}
        .overlay(alignment:.bottomLeading) {
            Label(detail,systemImage:symbol).font(.caption2.weight(.semibold)).lineLimit(2).foregroundColor(.white).padding(8)
        }
        .clipped()
        // .clipped() schneidet nur das Bild ab, nicht die Tippfläche.
        .contentShape(Rectangle()).accessibilityLabel(title.isEmpty ? featureText("Inhalt öffnen","Open content"):title)
    }
    private func placeholder(_ title:String,_ symbol:String)->some View {
        VStack(spacing:10){Image(systemName:symbol).font(.title2).foregroundColor(AppColor.accent);Text(title).font(.caption).lineLimit(5).multilineTextAlignment(.center).foregroundColor(AppColor.textPrimary)}.padding(10)
    }
}
/// Uses the same player, interactions and comments as the feed, in a pushed destination.
struct ContentDestinationView:View {
    let item:FeedItem
    @EnvironmentObject private var auth:AuthViewModel
    @StateObject private var vm=FeedViewModel()
    @State private var active=false
    @ObservedObject private var voiceCall=GroupVoiceCallRouter.shared
    @ObservedObject private var overlay=OverlayState.shared
    @State private var ready=false
    @State private var author:String?
    @Environment(\.dismiss) private var dismiss
    /// Videos blenden die Tab-Leiste aus und laufen wie im Feed bildschirmfüllend.
    @StateObject private var hidesTabBar:TabBarHider
    private let repository=FeedRepository()
    init(item:FeedItem){self.item=item;_hidesTabBar=StateObject(wrappedValue:TabBarHider(active:item.isVideo))}
    var body:some View {
        ZStack {
            (item.isVideo ? Color.black : AppColor.background).ignoresSafeArea()
            if let user=auth.currentUser,ready {
                if vm.items.isEmpty {Text(featureText("Dieser Inhalt ist nicht mehr verfügbar.","This content is no longer available.")).foregroundColor(AppColor.textSecondary)}
                // Eigene und fremde Profilvideos sehen exakt so aus wie im Feed (gleiche Seite, Aktionsleiste, Kommentare, Menü).
                else if item.isVideo {
                    ShortsPagerView(items:vm.videos,user:user,vm:vm,isFeedActive:active && voiceCall.groupId==nil && author==nil && !overlay.covered,onAuthorTap:{author=$0})
                        .overlay(alignment:.topLeading){
                            Button{dismiss()}label:{Image(systemName:"chevron.left").font(.body.weight(.semibold)).foregroundColor(.white).frame(width:40,height:40).background(Color.black.opacity(0.35),in:Circle())}
                                .padding(.leading,RVSpacing.m).padding(.top,RVSpacing.s).accessibilityLabel(Text(featureText("Zurück","Back")))
                        }
                }
                else {PostListView(items:vm.posts,user:user,vm:vm,topInset:0,onAuthorTap:{author=$0})}
            } else {ProgressView().tint(AppColor.accent)}
        }.navigationTitle(item.isVideo ? "Video":featureText("Beitrag","Post")).navigationBarTitleDisplayMode(.inline).toolbar(item.isVideo ? .hidden : .visible,for:.navigationBar)
        .onAppear {active=true}.onDisappear {active=false}
        .task {guard let user=auth.currentUser else{return};await vm.load(user:user)
            let fresh=vm.items.first(where:{$0.id==item.id})
            var resolved=fresh
            if resolved==nil {
                if item.isVideo,let videos=try? await repository.getShortsByAuthor(uid:item.authorUid),let video=videos.first(where:{$0.id==item.id}){resolved = .video(video)}
                if !item.isVideo,let posts=try? await repository.getPostsByAuthor(uid:item.authorUid),let post=posts.first(where:{$0.id==item.id}){resolved = .post(post)}
            }
            vm.allowsLoadMore=false
            var list=resolved.map{[$0]} ?? []
            // Videos: weitere Videos derselben Person zum Wischen, das angetippte steht vorn.
            if item.isVideo,resolved != nil,let others=try? await repository.getShortsByAuthor(uid:item.authorUid){
                list += others.filter{$0.id != item.id && !$0.isHiddenByModerator}.sorted{$0.createdAtEpochMillis>$1.createdAtEpochMillis}.map{FeedItem.video($0)}
            }
            vm.pinnedIds=Set(list.map(\.id));vm.items=list;vm.selectedCategory=nil;vm.followingOnly=false;ready=true
            if item.isVideo {vm.searchFocusId=item.id}}
        .navigationDestination(isPresented:Binding(get:{author != nil},set:{if !$0{author=nil}})){if let author {UserProfileView(uid:author)}}
        .sheet(item:$vm.commentsItem) {selected in if let user=auth.currentUser {CommentsSheet(item:selected,user:user,vm:vm,onAuthorTap:{uid in vm.closeComments();author=uid})}}
        .toast($vm.toast).toast($vm.errorToast,isError:true)
    }
}

/// Profilinhalte werden immer in einer Hochformatfläche geöffnet. Querformatvideos
/// bleiben vollständig sichtbar und werden darin letterboxed, statt den Profilweg
/// in eine eigene Querformatdarstellung wechseln zu lassen.
struct ProfilePortraitVideoView: View {
    let video: ShortVideo
    let user: User
    @ObservedObject var vm: FeedViewModel
    @State private var active = true
    @Environment(\.dismiss) private var dismiss
    private var isOwn: Bool { video.authorUid == user.uid }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                if let url = URL(string: video.videoUrl), !video.videoUrl.isEmpty {
                    let width = min(geometry.size.width, geometry.size.height * 9 / 16)
                    let height = min(geometry.size.height, geometry.size.width * 16 / 9)
                    ShortVideoPlayer(url: url, isActive: active)
                        .frame(width: width, height: height)
                } else {
                    Text(featureText("Dieses Video ist nicht verfügbar.", "This video is unavailable."))
                        .foregroundColor(AppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .navigationTitle(featureText("Video", "Video"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Dreipunkt-Menü wie im Feed und wie bei Android: eigene Videos löschen, fremde melden/blockieren.
            ToolbarItem(placement: .navigationBarTrailing) {
                ItemMenu(
                    isOwn: isOwn,
                    canDelete: isOwn || user.role == .admin,
                    canModerate: false,
                    isModeratorHidden: video.isHiddenByModerator,
                    onDelete: { Task { await vm.deleteItem(.video(video), user: user); dismiss() } },
                    onModerate: { Task { await vm.setModeratorHidden(.video(video), hidden: !video.isHiddenByModerator, user: user) } },
                    onBlock: { Task { await vm.blockUser(video.authorUid, user: user); dismiss() } },
                    onReport: { Task { await vm.reportContent(.video(video)) } },
                    onMore: { vm.setPreference(.video(video), more: true) },
                    onLess: { vm.setPreference(.video(video), more: false) },
                    onUseSound: video.allowSoundReuse ? { Task { do { try await VideoSoundExtractor.requestReuse(of: video); dismiss() } catch let blocked as SoundNotAllowedError { vm.errorToast = blocked.localizedDescription } catch { vm.errorToast = featureText("Der Sound konnte nicht übernommen werden.", "This sound could not be used.") } } } : nil,
                    allowSoundReuse: isOwn ? video.allowSoundReuse : nil,
                    onToggleSoundReuse: isOwn ? { Task { await vm.setAllowSoundReuse(video, allowed: !video.allowSoundReuse) } } : nil,
                    authorName: video.authorUsername
                ) {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundColor(.white)
                }
            }
        }
        .onDisappear { active = false }
    }
}

private extension FeedItem {var stableMediaID:String {(isVideo ? "video:":"post:")+id}}
