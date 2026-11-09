import SwiftUI

struct ProfileMediaGrid:View {
    let videos:[ShortVideo]
    let posts:[Post]
    var own=false
    @State private var visible=30
    private let columns=[GridItem(.flexible(),spacing:3),GridItem(.flexible(),spacing:3),GridItem(.flexible(),spacing:3)]
    var body:some View {
        VStack(spacing:0) {
            // Reiterleiste wie im Referenzdesign: Symbol mit Unterstrich, feine Trennlinie über die ganze Breite.
            VStack(spacing:8) {
                Image(systemName:"square.grid.3x3.fill").font(.system(size:18,weight:.semibold)).foregroundColor(AppColor.textPrimary)
                Capsule().fill(AppColor.textPrimary).frame(width:44,height:2)
            }
            .frame(maxWidth:.infinity).padding(.top,10)
            .overlay(alignment:.bottom){Rectangle().fill(AppColor.separator).frame(height:0.5)}
            .accessibilityElement(children:.ignore).accessibilityLabel(featureText("Inhalte","Content"))
            .padding(.bottom,2)
            if contents.isEmpty {empty}
            LazyVGrid(columns:columns,spacing:3) {
                ForEach(Array(contents.prefix(visible)),id:\.stableMediaID) { item in mediaLink(item) }
            }
            if visible < contents.count {Button(featureText("Mehr anzeigen","Show more")){visible+=30}.font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent).padding(12)}
        }.foregroundColor(AppColor.textPrimary)
    }
    private var contents:[FeedItem] {
        let combined = videos.map {FeedItem.video($0)} + posts.map {FeedItem.post($0)}
        return combined.sorted {a,b in a.createdAtEpochMillis == b.createdAtEpochMillis ? a.stableMediaID < b.stableMediaID : a.createdAtEpochMillis > b.createdAtEpochMillis}
    }
    @ViewBuilder private func mediaLink(_ item:FeedItem)->some View {
        switch item {
        case .video(let video):
            NavigationLink {
                if own && video.processingStatus != "ready" {OwnVideoDetailView(video:video)} else {ContentDestinationView(item:item)}
            } label:{tile(image:video.thumbnailUrl,title:video.caption,symbol:"play",detail:own && video.processingStatus != "ready" ? NSLocalizedString("upload_state_\(video.processingStatus)",comment:""):"\(video.viewCount)")}.buttonStyle(.plain)
        case .post(let post):
            NavigationLink {ContentDestinationView(item:item)} label:{tile(image:post.imageUrl,title:post.text,symbol:"photo.on.rectangle",detail:"\(post.likeCount) ♥")}.buttonStyle(.plain)
        }
    }
    private var empty:some View {Text(featureText("Hier erscheinen deine Inhalte.","Content appears here.")).font(.subheadline).foregroundColor(AppColor.textSecondary).frame(maxWidth:.infinity,minHeight:130)}
    private func tile(image:String?,title:String,symbol:String,detail:String)->some View {
        Color.clear.aspectRatio(0.72,contentMode:.fit).overlay {
            GeometryReader {geo in
                ZStack(alignment:.bottomLeading) {
                    AppColor.surface
                    if let image,let url=URL(string:image) {AsyncImage(url:url){phase in if let loaded=phase.image {loaded.resizable().scaledToFill()} else {placeholder(title,symbol)}}}
                    else {placeholder(title,symbol)}
                    LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)
                    Label(detail,systemImage:symbol).font(.caption2.weight(.semibold)).lineLimit(2).foregroundColor(.white).padding(8)
                }.frame(width:geo.size.width,height:geo.size.height).clipped()
            }
        }.clipped().accessibilityLabel(title.isEmpty ? featureText("Inhalt öffnen","Open content"):title)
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
    @State private var ready=false
    @State private var author:String?
    private let repository=FeedRepository()
    var body:some View {
        ZStack {
            (item.isVideo ? Color.black : AppColor.background).ignoresSafeArea()
            if let user=auth.currentUser,ready {
                if vm.items.isEmpty {Text(featureText("Dieser Inhalt ist nicht mehr verfügbar.","This content is no longer available.")).foregroundColor(AppColor.textSecondary)}
                else if item.isVideo {ShortsPagerView(items:vm.videos,user:user,vm:vm,isFeedActive:active,onAuthorTap:{author=$0}).environment(\.colorScheme,.dark)}
                else {PostListView(items:vm.posts,user:user,vm:vm,topInset:0,onAuthorTap:{author=$0})}
            } else {ProgressView().tint(AppColor.accent)}
        }.navigationTitle(item.isVideo ? "Video":featureText("Beitrag","Post")).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
        .onAppear {active=true}.onDisappear {active=false}
        .task {guard let user=auth.currentUser else{return};await vm.load(user:user)
            let fresh=vm.items.first(where:{$0.id==item.id})
            var resolved=fresh
            if resolved==nil {
                if item.isVideo,let videos=try? await repository.getShortsByAuthor(uid:item.authorUid),let video=videos.first(where:{$0.id==item.id}){resolved = .video(video)}
                if !item.isVideo,let posts=try? await repository.getPostsByAuthor(uid:item.authorUid),let post=posts.first(where:{$0.id==item.id}){resolved = .post(post)}
            }
            vm.items=resolved.map{[$0]} ?? [];vm.selectedCategory=nil;vm.followingOnly=false;ready=true}
        .navigationDestination(isPresented:Binding(get:{author != nil},set:{if !$0{author=nil}})){if let author {UserProfileView(uid:author)}}
        .sheet(item:$vm.commentsItem) {selected in if let user=auth.currentUser {CommentsSheet(item:selected,user:user,vm:vm,onAuthorTap:{uid in vm.closeComments();author=uid})}}
        .toast($vm.toast).toast($vm.errorToast,isError:true)
    }
}

private extension FeedItem {var stableMediaID:String {(isVideo ? "video:":"post:")+id}}
