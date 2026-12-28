import SwiftUI
import PhotosUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

struct CommunityBadgeRow:View {
    let badges:[ProfileBadge]
    var body:some View {
        if !badges.isEmpty {
            // Passt die Reihe, steht sie mittig; sonst lässt sie sich mit Randabstand seitlich schieben.
            ViewThatFits(in: .horizontal) {
                row
                ScrollView(.horizontal, showsIndicators: false) { row }
            }
        }
    }
    private var row: some View {
        HStack(spacing:8){
            ForEach(badges.filter{$0.kind == "COMMUNITY"}){badge in
                HStack(spacing:6){
                    CachedAsyncImage(url:URL(string:badge.imageUrl),maxPixels:RVImageCache.avatarPixels){phase in if let image=phase.image {image.resizable().scaledToFit()} else {Image(systemName:"rosette")}}.frame(width:22,height:22)
                    Text(badge.name).font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                }.padding(.horizontal,10).padding(.vertical,7).background(AppColor.surfaceElevated,in:Capsule())
            }
        }
        .padding(.horizontal, RVSpacing.l)
    }
}

struct BlockedCommunityProfile:Identifiable {let id:String;let user:User?}

@MainActor final class CommunityToolsModel:ObservableObject {
    @Published var blocked:[BlockedCommunityProfile]=[]
    @Published var badges:[ProfileBadge]=[]
    @Published var awarded:Set<String>=[]
    @Published var busy=false
    @Published var error:String?
    private let functions=Functions.functions(region:"europe-west3")
    private let db=Firestore.firestore()
    func call(_ name:String,_ data:[String:Any]=[:]) async throws -> [String:Any] {
        try await functions.httpsCallable(name).call(data).data as? [String:Any] ?? [:]
    }
    func load(_ mode:String,target:String?) async throws {
        if mode == "blocked" {
            let ids=try await SocialRepository().getBlockedUids()
            var rows:[BlockedCommunityProfile]=[]
            for id in ids.sorted() {rows.append(BlockedCommunityProfile(id:id,user:try await AuthRepository().getUserById(uid:id)))}
            blocked=rows
        }
        if mode == "badges" {
            let result=try await call("getProfileBadges")
            badges=(result["badges"] as? [[String:Any]] ?? []).compactMap{row in
                guard let id=row["id"] as? String,let name=row["name"] as? String,let image=row["imageUrl"] as? String else{return nil}
                return ProfileBadge(id:id,name:name,imageUrl:image,kind:"COMMUNITY")
            }
            if let target {awarded=Set(try await db.collection("users").document(target).getDocument().data()?["profileBadgeIds"] as? [String] ?? [])}
        }
    }
    func run(_ operation:@escaping () async throws -> Void) {
        guard !busy else{return};busy=true;error=nil
        Task {do {try await operation()}catch {self.error=error.localizedDescription};busy=false}
    }
    /// Zeile sofort entfernen; scheitert es, kommt sie mit Fehlermeldung zurück.
    func unblock(_ uid:String) {
        guard let row=blocked.first(where:{$0.id == uid}) else{return}
        blocked.removeAll{$0.id == uid};error=nil
        Task {
            do {try await SocialRepository().unblockUser(blockedUid:uid)}
            catch {blocked.append(row);self.error=error.localizedDescription}
        }
    }
    func toggleBadge(_ badgeId:String,target:String) {
        let enabled = !awarded.contains(badgeId)
        if enabled {awarded.insert(badgeId)} else {awarded.remove(badgeId)}
        error=nil
        Task {
            do {_ = try await call("assignProfileBadge",["uid":target,"badgeId":badgeId,"enabled":enabled])}
            catch {
                if enabled {awarded.remove(badgeId)} else {awarded.insert(badgeId)}
                self.error=error.localizedDescription
            }
        }
    }
}

struct CommunityToolsView:View {
    let mode:String
    var user:User?=nil
    var targetUid:String?=nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var auth:AuthViewModel
    @StateObject private var vm=CommunityToolsModel()
    @State private var draft=""
    @State private var item:PhotosPickerItem?
    @State private var imageBase64:String?
    private var title:String {mode == "name" ? featureText("Anzeigename","Display name") : mode == "blocked" ? featureText("Blockierte Nutzer","Blocked profiles") : featureText("Community-Abzeichen","Community badges")}
    private var nextChange:Date {Date(timeIntervalSince1970:Double((user?.displayNameChangedAtEpochMillis ?? 0)+86_400_000)/1000)}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                if vm.busy {ProgressView().tint(AppColor.accent)}
                if let error=vm.error {Text(error).foregroundColor(AppColor.error)}
                if mode == "name" {nameSection}
                if mode == "blocked" {blockedSection}
                if mode == "badges" {badgesSection}
            }.padding(20)
        }.background(AppColor.background).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task {draft=mode == "name" ? (user?.displayName.isEmpty == false ? user!.displayName : user?.username ?? "") : "";vm.run{try await vm.load(mode,target:targetUid)}}
        .onChange(of:item){newItem in
            guard let newItem else{return}
            vm.run {
                guard let data=try await newItem.loadTransferable(type:Data.self),let image=UIImage(data:data) else {throw NSError(domain:"RideVerse",code:1,userInfo:[NSLocalizedDescriptionKey:featureText("Bild konnte nicht geladen werden.","Could not load image.")])}
                // scale = 1: sonst rendert iOS mit Bildschirmfaktor (3x = 576 px) und das PNG überschreitet die 500-KB-Grenze des Servers.
                let format=UIGraphicsImageRendererFormat.default();format.scale=1
                let renderer=UIGraphicsImageRenderer(size:CGSize(width:192,height:192),format:format)
                let small=renderer.image{_ in image.draw(in:CGRect(x:0,y:0,width:192,height:192))}
                imageBase64=small.pngData()?.base64EncodedString()
            }
        }
    }
    private var nameSection:some View {
        VStack(alignment:.leading,spacing:16){
            Text(featureText("Dein Anzeigename muss nicht eindeutig sein. Du kannst ihn alle 24 Stunden ändern. Deine eindeutige @Benutzername bleibt erhalten.","Your display name does not have to be unique. Change it once every 24 hours. Your unique @username stays the same.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            RidiverseTextField(label:LocalizedStringKey(featureText("Anzeigename","Display name")),text:$draft)
            if nextChange > Date() {Text(featureText("Wieder änderbar: ","Change again: ")+nextChange.formatted()).font(.footnote).foregroundColor(AppColor.textSecondary)}
            RidiversePrimaryButton(title:LocalizedStringKey(featureText("Speichern","Save")),isEnabled:!vm.busy && (1...40).contains(draft.trimmingCharacters(in:.whitespacesAndNewlines).count) && nextChange <= Date()) {
                saveName()
            }
        }
    }
    /// Neuer Name gilt sofort; lehnt der Server ab, kommt der alte zurück.
    private func saveName() {
        let name = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        let before = auth.currentUser?.displayName ?? ""
        let model = vm, session = auth
        let changedBefore = session.currentUser?.displayNameChangedAtEpochMillis
        session.currentUser?.displayName = name
        session.currentUser?.displayNameChangedAtEpochMillis = Int64(Date().timeIntervalSince1970 * 1000)
        RVHaptic.light()
        dismiss()
        Task { @MainActor in
            do { _ = try await model.call("updateDisplayName",["displayName":name]) }
            catch {
                session.currentUser?.displayName = before
                session.currentUser?.displayNameChangedAtEpochMillis = changedBefore
                session.toastMessage = error.localizedDescription
            }
        }
    }
    private var blockedSection:some View {
        VStack(alignment:.leading,spacing:16){
            if !vm.busy && vm.blocked.isEmpty {Text(featureText("Du hast niemanden blockiert.","You have not blocked anyone.")).foregroundColor(AppColor.textSecondary)}
            ForEach(vm.blocked){row in
                VStack(alignment:.leading,spacing:8){
                    UsernameLabel(username:row.user?.username ?? featureText("Gelöschtes Profil","Deleted profile"),isVerified:false,uid:row.id)
                    if let user=row.user {Text("@"+user.username).font(.caption).foregroundColor(AppColor.textSecondary)}
                    RidiverseSecondaryButton(title:LocalizedStringKey(featureText("Entblockieren","Unblock")),isEnabled:true){vm.unblock(row.id)}
                }
            }
        }
    }
    private var badgesSection:some View {
        VStack(alignment:.leading,spacing:16){
            Text(featureText("Nur vom Admin vergebene Community-Abzeichen. Keine offizielle Verifizierung.","Community badges awarded only by the admin. They do not indicate official verification.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            if targetUid == nil {createBadgeSection}
            ForEach(vm.badges){badge in
                CommunityBadgeRow(badges:[badge])
                if let targetUid {
                    RidiverseSecondaryButton(title:LocalizedStringKey(vm.awarded.contains(badge.id) ? featureText("Entziehen","Remove") : featureText("Verleihen","Award")),isEnabled:!vm.busy) {
                        vm.toggleBadge(badge.id,target:targetUid)
                    }
                }
            }
        }
    }
    private var createBadgeSection:some View {
        VStack(alignment:.leading,spacing:12){
            RidiverseTextField(label:LocalizedStringKey(featureText("Abzeichenname","Badge name")),text:$draft)
            PhotosPicker(selection:$item,matching:.images){Label(imageBase64 == nil ? featureText("Bild auswählen","Select image") : featureText("Bild ausgewählt – ändern","Image selected – change"),systemImage:"photo")}.tint(AppColor.accent).disabled(vm.busy)
            RidiversePrimaryButton(title:LocalizedStringKey(featureText("Abzeichen erstellen","Create badge")),isEnabled:!vm.busy && imageBase64 != nil && (1...40).contains(draft.trimmingCharacters(in:.whitespacesAndNewlines).count)) {
                vm.run {_ = try await vm.call("createProfileBadge",["name":draft,"imageBase64":imageBase64!]);draft="";imageBase64=nil;try await vm.load(mode,target:nil)}
            }
        }
    }
}
