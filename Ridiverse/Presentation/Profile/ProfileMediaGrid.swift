import SwiftUI

struct ProfileMediaGrid:View {
    let videos:[ShortVideo]
    let posts:[Post]
    var own=false
    @State private var showingPosts=false
    @State private var visible=30
    private let columns=[GridItem(.flexible(),spacing:3),GridItem(.flexible(),spacing:3),GridItem(.flexible(),spacing:3)]
    var body:some View {
        VStack(spacing:14) {
            HStack(spacing:28) {
                Button {showingPosts=false;visible=30} label:{Label(featureText("Videos","Videos"),systemImage:"play.rectangle").foregroundColor(showingPosts ? AppColor.onDarkMuted:AppColor.volt)}
                Button {showingPosts=true;visible=30} label:{Label(featureText("Beiträge","Posts"),systemImage:"square.grid.3x3").foregroundColor(showingPosts ? AppColor.volt:AppColor.onDarkMuted)}
            }.font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity,minHeight:44)
            if showingPosts {
                if posts.isEmpty {empty}
                LazyVGrid(columns:columns,spacing:3) {
                    ForEach(posts.prefix(visible)) {post in
                        NavigationLink {ContentDestinationView(item:.post(post))} label:{tile(image:post.imageUrl,title:post.text,symbol:"photo.on.rectangle",detail:"\(post.likeCount) ♥")}.buttonStyle(.plain)
                    }
                }
            } else {
                if videos.isEmpty {empty}
                LazyVGrid(columns:columns,spacing:3) {
                    ForEach(videos.prefix(visible)) {video in
                        NavigationLink {
                            if own && video.processingStatus != "ready" {OwnVideoDetailView(video:video)} else {ContentDestinationView(item:.video(video))}
                        } label:{tile(image:video.thumbnailUrl,title:video.caption,symbol:"play.fill",detail:own && video.processingStatus != "ready" ? NSLocalizedString("upload_state_\(video.processingStatus)",comment:""):"\(video.viewCount)")}.buttonStyle(.plain)
                    }
                }
            }
            if visible<(showingPosts ? posts.count:videos.count){Button(featureText("Mehr anzeigen","Show more")){visible+=30}.font(.subheadline).padding(8)}
        }.foregroundColor(AppColor.onDark)
    }
    private var empty:some View {Text(featureText("Hier erscheinen deine Inhalte.","Content appears here.")).font(.subheadline).foregroundColor(AppColor.onDarkMuted).frame(maxWidth:.infinity,minHeight:130)}
    private func tile(image:String?,title:String,symbol:String,detail:String)->some View {
        Color.clear.aspectRatio(0.72,contentMode:.fit).overlay {
            GeometryReader {geo in
                ZStack(alignment:.bottomLeading) {
                    AppColor.surfaceDark
                    if let image,let url=URL(string:image) {AsyncImage(url:url){phase in if let loaded=phase.image {loaded.resizable().scaledToFill()} else {placeholder(title,symbol)}}}
                    else {placeholder(title,symbol)}
                    LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)
                    Label(detail,systemImage:symbol).font(.caption2.weight(.semibold)).lineLimit(2).foregroundColor(.white).padding(8)
                }.frame(width:geo.size.width,height:geo.size.height).clipped()
            }
        }.clipped().accessibilityLabel(title.isEmpty ? featureText("Inhalt öffnen","Open content"):title)
    }
    private func placeholder(_ title:String,_ symbol:String)->some View {
        VStack(spacing:10){Image(systemName:symbol).font(.title2).foregroundColor(AppColor.volt);Text(title).font(.caption).lineLimit(5).multilineTextAlignment(.center).foregroundColor(AppColor.onDark)}.padding(10)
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
            AppColor.backgroundDark.ignoresSafeArea()
            if let user=auth.currentUser,ready {
                if vm.items.isEmpty {Text(featureText("Dieser Inhalt ist nicht mehr verfügbar.","This content is no longer available.")).foregroundColor(AppColor.onDarkMuted)}
                else if item.isVideo {ShortsPagerView(items:vm.videos,user:user,vm:vm,isFeedActive:active,onAuthorTap:{author=$0})}
                else {PostListView(items:vm.posts,user:user,vm:vm,topInset:0,onAuthorTap:{author=$0})}
            } else {ProgressView().tint(AppColor.volt)}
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
