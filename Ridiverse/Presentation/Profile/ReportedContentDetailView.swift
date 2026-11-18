import SwiftUI
import FirebaseFunctions

@MainActor final class ReportedContentModel:ObservableObject {
    @Published var data:[String:Any]?
    @Published var error:String?
    @Published var busy=false
    func load(_ id:String) async {
        do {data=try await Functions.functions(region:"europe-west3").httpsCallable("getReportedContent").call(["reportId":id]).data as? [String:Any]}
        catch {self.error=error.localizedDescription}
    }
}

struct ReportedContentDetailView:View {
    let report:AdminContentReport
    var resolve:(String) async -> Void
    /// Konten sperren nur der Admin; Moderatoren sehen den Knopf nicht (Server erzwingt es auch).
    var canBan:Bool = true
    @StateObject private var vm=ReportedContentModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var active=false
    @State private var confirmBan=false
    private var target:[String:Any] {vm.data?["target"] as? [String:Any] ?? [:]}
    private var parent:[String:Any]? {vm.data?["parent"] as? [String:Any]}
    private var type:String {vm.data?["type"] as? String ?? report.type}
    private var media:[String:Any]? {type == "short" || type == "post" || type == "story" ? target : parent}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                if let error=vm.error {Text(error).foregroundColor(AppColor.error)}
                if vm.data == nil && vm.error == nil {ProgressView().tint(AppColor.accent)}
                if vm.data?["missing"] as? Bool == true {Text(featureText("Dieser Inhalt wurde bereits entfernt.","This content has already been removed.")).foregroundColor(AppColor.textSecondary)}
                if !target.isEmpty {originalContent}
                Text(report.reason).font(.footnote).foregroundColor(AppColor.textSecondary)
                moderationActions
            }.padding(16)
        }.background(RVBackdrop())
        .navigationTitle(featureText("Gemeldeter Inhalt","Reported content")).navigationBarTitleDisplayMode(.inline)
        .task {await vm.load(report.id)}
        .alert(featureText("Konto wirklich sperren?","Really suspend this account?"),isPresented:$confirmBan){
            Button(featureText("Sperren","Suspend"),role:.destructive){perform("ban")}
            Button(featureText("Abbrechen","Cancel"),role:.cancel){}
        }
        .onAppear {active=true}.onDisappear {active=false}
    }
    private var originalContent:some View {
        VStack(alignment:.leading,spacing:16){
            if type == "comment" || type == "message" {reportedText}
            if let media {
                if let video=media["videoUrl"] as? String,let url=URL(string:video),!video.isEmpty {ShortVideoPlayer(url:url,isActive:active && phase == .active).frame(height:420).clipShape(RoundedRectangle(cornerRadius:14))}
                if let image=media["imageUrl"] as? String,let url=URL(string:image){AsyncImage(url:url){image in image.resizable().scaledToFit()} placeholder:{ProgressView()}.frame(maxHeight:400)}
                Text(featureText("Kontext","Context")).font(.caption).foregroundColor(AppColor.textSecondary)
                author(media)
                Text((media["caption"] as? String) ?? (media["text"] as? String) ?? "").foregroundColor(AppColor.textPrimary)
            }
            if type == "profile" {
                UsernameLabel(username:target["username"] as? String ?? "",isVerified:false,uid:vm.data?["targetId"] as? String)
                Text("@"+(target["username"] as? String ?? "")).foregroundColor(AppColor.textSecondary)
            }
            if type == "repair" {Text((target["description"] as? String) ?? (target["meaning"] as? String) ?? (target["title"] as? String) ?? "").foregroundColor(AppColor.textPrimary)}
        }
    }
    private var reportedText:some View {
        VStack(alignment:.leading,spacing:12){
            Text(type == "comment" ? featureText("Gemeldeter Kommentar","Reported comment") : featureText("Gemeldete Nachricht","Reported message")).font(.headline).foregroundColor(AppColor.accent)
            author(target)
            Text(target["text"] as? String ?? "").font(.body).foregroundColor(AppColor.textPrimary).textSelection(.enabled)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(AppColor.surface).clipShape(RoundedRectangle(cornerRadius:14))
    }
    private func author(_ row:[String:Any])->some View {
        UsernameLabel(username:(row["authorUsername"] as? String) ?? (row["senderUsername"] as? String) ?? "",isVerified:false,uid:(row["authorUid"] as? String) ?? (row["senderUid"] as? String))
    }
    private var moderationActions:some View {
        VStack(spacing:12){
            action(featureText("Falschmeldung / Freigeben","Dismiss / Allow"),"dismiss")
            if !["profile","repair"].contains(type){action(featureText("Inhalt verdecken","Hide content"),"hide")}
            if type != "profile" {action(featureText("Inhalt löschen","Delete content"),"delete",true)}
            if canBan && type != "repair" {action(featureText("Account sperren","Ban account"),"ban",true)}
        }
    }
    private func action(_ title:String,_ value:String,_ destructive:Bool=false)->some View {
        RidiverseSecondaryButton(title:LocalizedStringKey(title),isEnabled:!vm.busy,isDestructive:destructive){if value == "ban" {confirmBan=true} else {perform(value)}}
    }
    private func perform(_ value:String){guard !vm.busy else{return};vm.busy=true;Task{await resolve(value);dismiss()}}
}
