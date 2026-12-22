import SwiftUI
import PhotosUI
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
        let started=Date()
        do { let result=try await call("getGarageBackdrop");guard owner==uid,loadedAt<started else{return};selectedURL=result["selectedUrl"] as? String;if let uid { UserDefaults.standard.set(selectedURL,forKey:"garage-backdrop-"+uid) };loadedAt=Date() }catch{}
    }
    func load() async {
        guard !busy else{return};busy=true;defer{busy=false}
        let started=Date()
        do { let result=try await call("getGarageBackgrounds");items=result.featureRows("items");canReview=result.featureBool("canReview");canDelete=result.featureBool("canDelete");if loadedAt<started{selectedURL=result["selectedUrl"] as? String} }catch{message=error.localizedDescription}
    }
    /// Der Hintergrund wechselt sofort; lehnt der Server ab, kommt der vorherige zurück. `url` ist die Adresse aus der Liste.
    func select(_ id:String?,url:String?) async {
        guard selectedURL != url else{return}
        let previous=selectedURL
        show(url);loadedAt=Date();RVHaptic.light()
        do {
            let result=try await call("selectGarageBackground",["id":id as Any? ?? NSNull()])
            guard selectedURL==url else{return} // inzwischen wurde etwas anderes gewählt
            show(result["url"] as? String)
        }catch{
            guard selectedURL==url else{return}
            show(previous);message=error.localizedDescription
        }
    }
    private func show(_ url:String?) {
        withAnimation(RVMotion.settle){selectedURL=url}
        if let uid=Auth.auth().currentUser?.uid { UserDefaults.standard.set(url,forKey:"garage-backdrop-"+uid) }
    }
    func upload(_ data:Data) async {
        guard !busy else{return};busy=true;defer{busy=false}
        do {
            // V3: gemeinsame Aufbereitung (auch große 48-MP-Fotos, Rückfall über UIImage, verständliche Fehlertexte statt -1016).
            let jpeg=try await Task.detached(priority:.userInitiated){try RVImagePrep.jpeg(from:data)}.value
            let result=try await call("uploadGarageBackground",["id":UUID().uuidString,"publishToCommunity":true,"imageBase64":jpeg.base64EncodedString()])
            message=result.featureString("status")=="PUBLIC" ? featureText("Dein Hintergrund ist verfügbar.","Your background is available.") : featureText("Dein Bild wartet auf eine menschliche Prüfung.","Your image is awaiting human review.")
        }catch{message=error.localizedDescription}
    }
    /// Löscht einen Hintergrund (Admin oder die hochladende Person; der Server prüft das). Identisch zu Android `GarageBackgroundRepository.delete`.
    func delete(_ id:String) async { await removeRow(id,"deleteGarageBackground",["id":id]) }
    func review(_ id:String,approve:Bool) async { await removeRow(id,"reviewGarageBackground",["id":id,"approve":approve]) }
    /// Nimmt den Eintrag sofort aus der Liste; bei einem Fehler steht er wieder an seiner Stelle.
    private func removeRow(_ id:String,_ name:String,_ data:[String:Any]) async {
        guard let index=items.firstIndex(where:{$0.featureString("id")==id}) else{return}
        let row=items[index]
        withAnimation(RVMotion.settle){_ = items.remove(at:index)}
        do{_ = try await call(name,data);await load()}
        catch{withAnimation(RVMotion.settle){items.insert(row,at:min(index,items.count))};message=error.localizedDescription}
    }
}

struct CommunityGarageBackgroundsView: View {
    @ObservedObject var model:CommunityGarageBackgrounds
    let uploadMode:Bool
    @Environment(\.dismiss) private var dismiss
    @State private var item:PhotosPickerItem?
    @State private var bytes:Data?
    @State private var consent=false
    @State private var pendingDelete:String?
    private func isSelected(_ row:[String:Any])->Bool{ model.selectedURL != nil && (row["url"] as? String) == model.selectedURL }
    private func statusText(_ status:String)->String{
        switch status {
        case "FAILED": return featureText("Hochladen fehlgeschlagen – du kannst den Eintrag löschen.","Upload failed – you can delete this entry.")
        case "PROCESSING": return featureText("Wird verarbeitet …","Processing …")
        case "REJECTED": return featureText("Abgelehnt","Rejected")
        default: return featureText("Wartet auf Freigabe","Awaiting approval")
        }
    }
    private func tile(_ row:[String:Any])->some View {
        VStack(alignment:.leading,spacing:RVSpacing.s){
            if row.featureString("status")=="PUBLIC" {
                let selected=isSelected(row)
                Button{Task{await model.select(row.featureString("id"),url:row["url"] as? String)}}label:{
                    BackgroundThumbnail(row:row)
                        .overlay(RoundedRectangle(cornerRadius:RVRadius.m).stroke(selected ? AppColor.pulse : AppColor.glassBorder,lineWidth:selected ? 3 : 0.5))
                        .overlay(alignment:.topTrailing){if selected{Image(systemName:"checkmark.circle.fill").font(.title3).foregroundColor(AppColor.pulse).padding(RVSpacing.s)}}
                }.buttonStyle(RVPressStyle())
                    .accessibilityLabel(row.featureString("title")).accessibilityAddTraits(selected ? [.isButton,.isSelected] : .isButton)
                Text(row.featureString("title")).font(.footnote.weight(.semibold)).lineLimit(1)
            }else{
                BackgroundThumbnail(row:row)
                Text(row.featureString("title")).font(.footnote.weight(.semibold)).lineLimit(1)
                Text(statusText(row.featureString("status"))).font(.caption).foregroundColor(AppColor.textSecondary)
                if model.canReview && row.featureString("status")=="REVIEW" {
                    HStack{
                        Button(featureText("Freigeben","Approve")){Task{await model.review(row.featureString("id"),approve:true)}}
                        Button(featureText("Ablehnen","Reject"),role:.destructive){Task{await model.review(row.featureString("id"),approve:false)}}
                    }.font(.footnote.weight(.semibold)).buttonStyle(.borderless)
                }
            }
            if model.canDelete || row["own"] as? Bool == true {
                Button(featureText("Löschen","Delete"),role:.destructive){pendingDelete=row.featureString("id")}.font(.footnote.weight(.semibold)).frame(minHeight:44)
            }
        }
    }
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
                        if model.selectedURL != nil {
                            Button{Task{await model.select(nil,url:nil)}}label:{Label(featureText("Wieder Fahrzeugfoto verwenden","Use vehicle photo again"),systemImage:"arrow.uturn.backward")}
                                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
                        }
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:RVSpacing.m,alignment:.top),count:2),spacing:RVSpacing.l){ForEach(model.items,id:\.featureIdentity){row in
                            tile(row)
                        }}
                    }
                    if model.busy{ProgressView().frame(maxWidth:.infinity)}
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

/// Vorschau eines Garagenhintergrunds in festem 16:9-Rahmen (Bild füllt und wird beschnitten, kein Balken-Effekt bei Hoch- oder
/// Querformat). Ohne Bild (wartend, fehlgeschlagen) eine neutrale Fläche mit Symbol statt eines leeren Rahmens.
private struct BackgroundThumbnail: View {
    let row:[String:Any]
    var body:some View {
        ZStack {
            Rectangle().fill(AppColor.surface)
            if let text=row["url"] as? String,let url=URL(string:text) {
                CachedAsyncImage(url:url){phase in
                    if let image=phase.image{image.resizable().scaledToFill()}
                    else if phase.error != nil{Image(systemName:"exclamationmark.triangle").foregroundColor(AppColor.textSecondary)}
                    else{ProgressView().tint(AppColor.accent)}
                }
            }else if let preview=row["previewBase64"] as? String,let data=Data(base64Encoded:preview),let image=UIImage(data:data){
                Image(uiImage:image).resizable().scaledToFill()
            }else{
                Image(systemName:"photo").foregroundColor(AppColor.textSecondary)
            }
        }
        .aspectRatio(16/9,contentMode:.fit)
        .clipShape(RoundedRectangle(cornerRadius:RVRadius.m))
        .contentShape(Rectangle())
    }
}
