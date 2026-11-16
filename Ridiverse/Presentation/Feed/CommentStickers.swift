import SwiftUI
import PhotosUI
import ImageIO

struct CommentStickerCard: View {
    let sticker: CommentSticker
    @State private var url: String?
    @State private var failed=false
    private var external: Bool {sticker.id.hasPrefix("giphy_") || sticker.id.hasPrefix("own_")}
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.xs) {
            if external {
                if failed {Text(featureText("Sticker nicht verfügbar","Sticker unavailable")).font(.footnote).foregroundColor(AppColor.textSecondary)}
                else {RemoteStickerImage(url:url).frame(width:120,height:120)}
                if sticker.id.hasPrefix("giphy_"){Text("Powered by GIPHY").font(.caption2).foregroundColor(AppColor.textSecondary)}
            }else{Text(sticker.title).font(.headline).foregroundColor(AppColor.accent)}
        }.task(id:sticker.id){
            guard external else{return}
            do {url=try await StickerLibraryRepository().media(sticker.id)}
            catch is CancellationError {}
            catch {failed=true}
        }
    }
}

struct CommentStickerPicker: View {
    let onPick: (String) -> Void
    @State private var own=false
    @State private var query=""
    @State private var rows:[LibrarySticker]=[]
    @State private var busy=false
    @State private var error:String?
    @State private var selected:PhotosPickerItem?
    private let repository=StickerLibraryRepository()
    var body: some View {
        VStack(alignment:.leading,spacing:RVSpacing.s){
            Picker("Sticker",selection:$own){Text("GIPHY").tag(false);Text(featureText("Eigene","My stickers")).tag(true)}.pickerStyle(.segmented).disabled(busy)
            if own {
                PhotosPicker(selection:$selected,matching:.images){Text(featureText("Bild als Sticker erstellen · Plus","Create sticker from photo · Plus")).font(.footnote)}.disabled(busy)
            }else{
                HStack {TextField(featureText("Sticker suchen","Search stickers"),text:$query).textFieldStyle(.roundedBorder).onSubmit {Task{await load()}}
                    Button(featureText("Suchen","Search")){Task{await load()}}.disabled(busy)}
            }
            if busy{ProgressView().tint(AppColor.accent)}
            if let error {Text(error).font(.footnote).foregroundColor(AppColor.textSecondary);Button(featureText("Erneut versuchen","Retry")){Task{await load()}}}
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:RVSpacing.s),count:3),spacing:RVSpacing.s){
                    ForEach(Array(rows.enumerated()),id:\.offset){entry in Button{onPick("rv-sticker:\(entry.element.id)")}
                        label:{RemoteStickerImage(url:entry.element.imageUrl).frame(height:72).frame(maxWidth:.infinity)}.buttonStyle(.plain).disabled(busy)}
                }
            }.frame(maxHeight:200)
            if !own {
                Text("Powered by GIPHY").font(.caption).foregroundColor(AppColor.textSecondary)
                if rows.count>=24{Button(featureText("Mehr anzeigen","Show more")){Task{await load(more:true)}}.disabled(busy)}
            }
        }.padding(RVSpacing.m).tint(AppColor.accent)
        .task(id:own){rows=[];await load()}
        .onChange(of:selected){item in guard let item else{return};Task{await create(item)}}
    }
    @MainActor private func load(more:Bool=false) async {
        guard !busy else{return};busy=true;error=nil;defer{busy=false}
        do {let found:[LibrarySticker];if own {found=try await repository.own()}else{found=try await repository.search(String(query.prefix(50)),offset:more ? rows.count:0)};rows=more ? rows+found:found}
        catch is CancellationError {}
        catch {self.error=featureText("Sticker konnten nicht geladen werden. GIPHY muss freigeschaltet sein; eigene Sticker benötigen Plus.","Could not load stickers. GIPHY must be configured; creating your own stickers requires Plus.")}
    }
    @MainActor private func create(_ item:PhotosPickerItem) async {
        guard !busy else{return};busy=true;error=nil;defer{busy=false}
        do {
            guard let data=try await item.loadTransferable(type:Data.self),data.count<=20_000_000,
                  let source=CGImageSourceCreateWithData(data as CFData,nil),let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:512,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary),let png=UIImage(cgImage:cg).pngData() else{throw URLError(.cannotDecodeContentData)}
            let saved=try await repository.create(png);onPick("rv-sticker:\(saved.id)")
        }catch{self.error=featureText("Sticker konnte nicht erstellt werden. Dafür benötigst du Plus.","Could not create sticker. This requires Plus.")}
    }
}
