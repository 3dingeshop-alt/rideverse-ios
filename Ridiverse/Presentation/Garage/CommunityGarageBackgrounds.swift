import SwiftUI
import PhotosUI
import ImageIO
import FirebaseFunctions
import FirebaseAuth

@MainActor final class CommunityGarageBackgrounds: ObservableObject {
    @Published var selectedURL: String?
    @Published var items: [[String:Any]] = []
    @Published var busy=false
    @Published var message: String?
    @Published var canReview=false
    @Published var canDelete=false
    private var owner: String?
    private var loadedAt=Date.distantPast
    private let api=Functions.functions(region:"europe-west3")
    private func call(_ name:String,_ data:[String:Any]=[:]) async throws -> [String:Any] {
        try await api.httpsCallable(name).call(data).data as? [String:Any] ?? [:]
    }
    func refresh() async {
        let uid=Auth.auth().currentUser?.uid
        if owner != uid { owner=uid;selectedURL=uid.flatMap { UserDefaults.standard.string(forKey:"garage-backdrop-"+$0) };items=[];loadedAt = .distantPast }
        guard uid != nil, Date().timeIntervalSince(loadedAt)>60 else { return }
        do { let result=try await call("getGarageBackdrop");guard owner==uid else{return};selectedURL=result["selectedUrl"] as? String;if let uid { UserDefaults.standard.set(selectedURL,forKey:"garage-backdrop-"+uid) };loadedAt=Date() }catch{}
    }
    func load() async {
        guard !busy else{return};busy=true;defer{busy=false}
        do { let result=try await call("getGarageBackgrounds");items=result.featureRows("items");canReview=result.featureBool("canReview");canDelete=result.featureBool("canDelete");selectedURL=result["selectedUrl"] as? String }catch{message=error.localizedDescription}
    }
    func select(_ id:String?) async {
        guard !busy else{return};busy=true;defer{busy=false}
        do {
            let result=try await call("selectGarageBackground",["id":id as Any? ?? NSNull()])
            selectedURL=result["url"] as? String
            if let uid=Auth.auth().currentUser?.uid { UserDefaults.standard.set(selectedURL,forKey:"garage-backdrop-"+uid) }
            if let text=selectedURL,let url=URL(string:text),url.scheme=="https",url.host=="firebasestorage.googleapis.com" {
                // Reuse the persistent image cache that GarageBackdrop reads, including offline.
                guard await RVImageCache.image(for:url) != nil else{throw URLError(.cannotDecodeContentData)}
            }
            message=featureText("Hintergrund übernommen.","Background selected.")
        }catch{message=error.localizedDescription}
    }
    func upload(_ data:Data) async {
        guard !busy else{return};busy=true;defer{busy=false}
        do {
            guard data.count<=30*1024*1024,let source=CGImageSourceCreateWithData(data as CFData,nil),
                  let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1600] as CFDictionary),
                  let jpeg=UIImage(cgImage:image).jpegData(compressionQuality:0.85),jpeg.count<=5*1024*1024 else{throw URLError(.cannotDecodeContentData)}
            let result=try await call("uploadGarageBackground",["id":UUID().uuidString,"publishToCommunity":true,"imageBase64":jpeg.base64EncodedString()])
            message=result.featureString("status")=="PUBLIC" ? featureText("Dein Hintergrund ist verfügbar.","Your background is available.") : featureText("Dein Bild wartet auf eine menschliche Prüfung.","Your image is awaiting human review.")
        }catch{message=error.localizedDescription}
    }
    /// Löscht einen Hintergrund (Admin oder die hochladende Person; der Server prüft das). Identisch zu Android `GarageBackgroundRepository.delete`.
    func delete(_ id:String) async {
        guard !busy else{return};busy=true
        do{_ = try await call("deleteGarageBackground",["id":id]);message=featureText("Hintergrund gelöscht.","Background deleted.")}catch{message=error.localizedDescription}
        busy=false;await load()
    }
    func review(_ id:String,approve:Bool) async {
        guard !busy else{return};busy=true
        do{_ = try await call("reviewGarageBackground",["id":id,"approve":approve])}catch{message=error.localizedDescription}
        busy=false;await load()
    }
}

struct CommunityGarageBackgroundsView: View {
    @ObservedObject var model:CommunityGarageBackgrounds
    let uploadMode:Bool
    let hasPlus:Bool
    @Environment(\.dismiss) private var dismiss
    @State private var item:PhotosPickerItem?
    @State private var bytes:Data?
    @State private var consent=false
    @State private var pendingDelete:String?
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:RVSpacing.l) {
                    if uploadMode {
                        Text(featureText("Nur hier ausdrücklich hochgeladene Bilder werden mit der Community geteilt. Deine Fahrzeugfotos bleiben privat.","Only images explicitly uploaded here are shared with the community. Your vehicle photos remain private.")).font(.subheadline)
                        PhotosPicker(selection:$item,matching:.images){Label(featureText("Bild auswählen","Choose image"),systemImage:"photo")}
                        if let bytes,let image=UIImage(data:bytes){Image(uiImage:image).resizable().scaledToFit()}
                        Toggle(featureText("Dieses Bild öffentlich als Garagenhintergrund teilen","Share this image publicly as a garage background"),isOn:$consent)
                        Button(featureText("Hintergrund hochladen","Upload background")){if let bytes{Task{await model.upload(bytes)}}}.buttonStyle(.borderedProminent).disabled(bytes==nil || !consent || model.busy)
                    }else{
                        Button(featureText("Wieder Fahrzeugfoto verwenden","Use vehicle photo again")){Task{await model.select(nil)}}.disabled(model.busy)
                        ForEach(model.items,id:\.featureIdentity){row in
                            VStack(alignment:.leading,spacing:RVSpacing.m){
                                if let text=row["url"] as? String,let url=URL(string:text){CachedAsyncImage(url:url){phase in if let image=phase.image{image.resizable().scaledToFit()}else{ZStack{RoundedRectangle(cornerRadius:RVSpacing.m).fill(AppColor.surface);ProgressView().tint(AppColor.accent)}.aspectRatio(16/9,contentMode:.fit)}}}
                                else if let preview=row["previewBase64"] as? String,let data=Data(base64Encoded:preview),let image=UIImage(data:data){Image(uiImage:image).resizable().scaledToFit()}
                                Text(row.featureString("title")).font(.headline)
                                if row.featureString("status")=="PUBLIC" {
                                    Button(hasPlus ? featureText("Herunterladen & verwenden","Download & use") : featureText("Mit Plus verwenden","Use with Plus")){Task{await model.select(row.featureString("id"))}}.disabled(model.busy || !hasPlus)
                                }else{
                                    Text(featureText("Wartet auf Freigabe","Awaiting approval")).font(.caption).foregroundColor(AppColor.textSecondary)
                                    if model.canReview && row.featureString("status")=="REVIEW" {
                                        HStack{
                                            Button(featureText("Freigeben","Approve")){Task{await model.review(row.featureString("id"),approve:true)}}
                                            Button(featureText("Ablehnen","Reject"),role:.destructive){Task{await model.review(row.featureString("id"),approve:false)}}
                                        }.disabled(model.busy)
                                    }
                                }
                                if model.canDelete || row["own"] as? Bool == true {
                                    Button(featureText("Löschen","Delete"),role:.destructive){pendingDelete=row.featureString("id")}.font(.body.weight(.semibold)).frame(minHeight:44).disabled(model.busy)
                                }
                                Divider()
                            }
                        }
                    }
                    if model.busy{ProgressView()}
                    if let message=model.message{Text(message).font(.footnote).foregroundColor(AppColor.textSecondary)}
                }.padding(RVSpacing.l)
            }.background(AppColor.background).foregroundColor(AppColor.textPrimary)
                .navigationTitle(featureText("Garagenhintergründe","Garage backgrounds"))
                .toolbar{ToolbarItem(placement:.confirmationAction){Button(featureText("Fertig","Done")){dismiss()}}}
        }.confirmationDialog(featureText("Hintergrund löschen?","Delete background?"),isPresented:Binding(get:{pendingDelete != nil},set:{if !$0{pendingDelete=nil}}),titleVisibility:.visible){
            Button(featureText("Endgültig löschen","Delete permanently"),role:.destructive){if let id=pendingDelete{Task{await model.delete(id)}};pendingDelete=nil}
            Button(featureText("Abbrechen","Cancel"),role:.cancel){pendingDelete=nil}
        }.task{if !uploadMode{await model.load()}}
            .onChange(of:item){value in Task{bytes=try? await value?.loadTransferable(type:Data.self)}}
    }
}
