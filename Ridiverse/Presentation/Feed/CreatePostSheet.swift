import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FirebaseFunctions

/// Wrapper, damit ein ausgewähltes Video als Datei (nicht komplett im Speicher) geladen wird.
struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedVideo(url: destination)
        }
    }
}

/// Erstellen-Dialog: Video, Bild oder Text-Beitrag, jeweils mit Fahrzeug-Kategorie.
struct CreatePostSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var auth: AuthViewModel
    @ObservedObject var vm: FeedViewModel

    enum Kind: String, CaseIterable, Identifiable {
        case video = "Video"
        case image = "Bild"
        case text = "Text"
        var id: String { rawValue }
    }

    @State private var allowance:[String:Any]=[:]
    @State private var allowanceFailed=false
    @State private var kind: Kind = .video
    @State private var category: VehicleCategory
    @State private var caption = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var pickedVideoURL: URL?
    @State private var pickedImageData: Data?
    @State private var isLoadingMedia = false
    @State private var showEditor = false
    @State private var errorText: String?

    init(vm: FeedViewModel, defaultCategory: VehicleCategory) {
        self.vm = vm
        _category = State(initialValue: defaultCategory)
    }

    private var canSubmit: Bool {
        if isLoadingMedia { return false }
        switch kind {
        case .video:
            if allowance.isEmpty || (!allowance.featureBool("isPlus") && allowance.featureNumber("remaining")<=0){return false}
            let title = caption.trimmingCharacters(in: .whitespacesAndNewlines)
            let tagCount = title.matches(of: /#[\p{L}\p{N}_]+/).count
            return pickedVideoURL != nil && !title.isEmpty && title.count <= 80 && tagCount <= 3
        case .image: return pickedImageData != nil
        case .text: return !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    kindPicker
                    mediaPanel
                    if kind == .video {allowancePanel}
                    categoryEditor
                    captionEditor
                    if let errorText {Text(errorText).font(.footnote).foregroundColor(AppColor.error)}
                    if kind == .video {videoHints}
                }.padding(20)
            }.scrollContentBackground(.hidden).background(Color.clear)
            .safeAreaInset(edge: .bottom) {
                RidiversePrimaryButton(title:LocalizedStringKey(featureText("Veröffentlichen","Publish")),isEnabled:canSubmit){submit()}
                    .padding(.horizontal,20).padding(.vertical,12).background(.ultraThinMaterial)
            }
            .navigationTitle(featureText("Neuer Beitrag","New post")).navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.cancellationAction){Button(featureText("Abbrechen","Cancel")){dismiss()}}}
            .toolbarBackground(.hidden, for: .navigationBar)
        }.rideverseAppearance()
        // Durchscheinendes Glas-Sheet wie die Suche (Android: `rvSheetGlass`).
        .rvGlassSheet()
        .presentationDetents([.fraction(0.88), .large])
        .presentationDragIndicator(.visible)
        .task {await loadDraftAndAllowance()}
        .fullScreenCover(isPresented:$showEditor) {
            if let source=pickedVideoURL {
                VideoEditorView(url:source,onCancel:{showEditor=false},onDone:{edited in
                    if let uid=auth.currentUser?.uid {pickedVideoURL=ComposerDraft.saveVideo(edited,uid)} else {pickedVideoURL=edited}
                    showEditor=false
                })
            }
        }
        .onChange(of:caption){value in if let uid=auth.currentUser?.uid {ComposerDraft.saveCaption(value,uid)}}
    }
    private var kindPicker:some View {
        Picker(featureText("Art","Type"),selection:$kind) {
            ForEach(Kind.allCases){value in Text(value == .image ? featureText("Bild","Image"):value.rawValue).tag(value)}
        }.pickerStyle(.segmented).onChange(of:kind){_ in pickerItem=nil;errorText=nil}
    }
    @ViewBuilder private var mediaPanel:some View {
        if kind != .text {
            VStack(spacing:14) {
                // Hochwertige Auswahlfläche statt grauem Balken: großes Symbol, klare Beschriftung, gestrichelte Kontur.
                PhotosPicker(selection:$pickerItem,matching:kind == .video ? PHPickerFilter.videos:PHPickerFilter.images) {
                    VStack(spacing:RVSpacing.s) {
                        if isLoadingMedia { ProgressView().tint(AppColor.accent) }
                        else {
                            Image(systemName:kind == .video ? "video.badge.plus":"photo.badge.plus")
                                .font(.system(size:26,weight:.semibold)).foregroundColor(AppColor.onBrand)
                                .frame(width:56,height:56).background(AppColor.brandGradient,in:Circle())
                        }
                        Text(selectionLabel).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        Text(kind == .video ? featureText("Hochformat empfohlen", "Portrait recommended") : featureText("Wird automatisch verkleinert, ohne Standortdaten", "Resized automatically, without location data"))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                    .frame(maxWidth:.infinity).frame(height:150)
                    .background(AppColor.fieldGlass,in:RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous))
                    .overlay(RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous).stroke(AppColor.separator,style:StrokeStyle(lineWidth:1,dash:[6,4])))
                }.onChange(of:pickerItem){value in Task {await loadPicked(value)}}
                if kind == .image,let data=pickedImageData,let image=UIImage(data:data) {
                    Image(uiImage:image).resizable().scaledToFill().frame(height:220).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:RVRadius.l,style:.continuous))
                }
                // Gewähltes Video vor dem Veröffentlichen ansehen.
                if kind == .video,let url=pickedVideoURL {PickedVideoPreview(url:url)}
                // Video bearbeiten (Ausschnitt, Tempo, Filter) – das Ergebnis ersetzt das gewählte Video; Upload bleibt unverändert.
                // Noch nicht freigegeben: Editor bleibt im Code, der Einstieg ist ausgeblendet (videoEditorEnabled).
                if videoEditorEnabled,kind == .video,pickedVideoURL != nil {
                    RidiverseSecondaryButton(title:LocalizedStringKey(featureText("Video bearbeiten","Edit video"))){showEditor=true}
                }
            }
        }
    }
    private var categoryEditor:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(featureText("Fahrzeug-Kategorie","Vehicle category")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            VehicleCategorySingleSelectRow(selected:$category)
        }
    }
    private var captionEditor:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(kind == .video ? featureText("Titel", "Title") : featureText("Beschreibung", "Description")).font(.subheadline.weight(.semibold))
                Spacer()
                if kind == .video { Text("\(caption.count)/80").font(.caption.monospacedDigit()).foregroundColor(AppColor.textSecondary) }
            }
            TextField(captionPlaceholder,text:$caption,axis:.vertical)
                .onChange(of:caption){value in if kind == .video && value.count>80 {caption=String(value.prefix(80))}}
                .lineLimit(3...8).padding(RVSpacing.m).background(AppColor.fieldGlass,in:RoundedRectangle(cornerRadius:RVRadius.m,style:.continuous)).foregroundColor(AppColor.textPrimary)
            Text(featureText("Dein Entwurf bleibt auf diesem Gerät für dein Konto gespeichert.","Your draft stays saved on this device for your account.")).font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }
    private var captionPlaceholder:String {
        switch kind {
        case .text:return featureText("Was gibt’s Neues?","What's new?")
        case .image:return featureText("Beschreibung (optional)","Description (optional)")
        case .video:return featureText("Videotitel (Pflicht, max. 80 Zeichen)","Video title (required, max. 80 characters)")
        }
    }
    private var allowancePanel:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(allowanceSummary)
            if !allowance.isEmpty && !allowance.featureBool("isPlus") {Text(resetSummary).font(.caption)}
            if allowanceFailed {Button(featureText("Erneut laden","Try again")){Task {await loadAllowance()}}}
        }.font(.subheadline).foregroundColor(AppColor.textSecondary)
    }
    private var allowanceSummary:String {
        if allowance.isEmpty {return allowanceFailed ? featureText("Upload-Limit konnte nicht geladen werden.","Could not load your upload allowance."):featureText("Verfügbares Kontingent wird geladen …","Loading your upload allowance …")}
        if allowance.featureBool("isPlus"){return featureText("Plus · kein Tageslimit für Video-Uploads","Plus · no daily video upload limit")}
        let available = max(0, Int(allowance.featureNumber("remaining")))
        if available == 0 { return NSLocalizedString("upload_quota_none_today", comment: "No free upload slots") }
        if available == 1 { return NSLocalizedString("upload_quota_one_today", comment: "One free upload slot") }
        return String(format: NSLocalizedString("upload_quota_remaining_today", comment: "Remaining free upload slots"), available)
    }
    private var resetSummary:String {
        let date=Date(timeIntervalSince1970:allowance.featureNumber("resetsAt")/1000).formatted()
        return featureText("Gelöschte Videos zählen weiter. Zurücksetzung: ","Deleted videos still count. Resets: ")+date
    }
    private var videoHints:some View {
        VStack(alignment:.leading,spacing:6) {
            if let user=auth.currentUser {Text(String(format:NSLocalizedString("feed_max_video_length",comment:""),vm.maxVideoSeconds(for:user)))}
            Text(featureText("Bis zu 3 Hashtags; Vorschlag: #EScooter  #Xiaomi  #RideVerse","Up to 3 hashtags; suggested: #EScooter  #Xiaomi  #RideVerse"))
        }.font(.footnote).foregroundColor(AppColor.textSecondary)
    }
    private func loadAllowance() async {
        allowanceFailed=false
        do {
            let result=try await Functions.functions(region:"europe-west3").httpsCallable("getShortUploadAllowance").call()
            allowance=result.data as? [String:Any] ?? [:]
        }catch {allowanceFailed=true}
    }
    private func loadDraftAndAllowance() async {
        if let uid=auth.currentUser?.uid {caption=ComposerDraft.caption(uid);pickedVideoURL=ComposerDraft.video(uid);pickedImageData=ComposerDraft.image(uid)}
        await loadAllowance()
    }

    private var selectionLabel: String {
        switch kind {
        case .video: return pickedVideoURL == nil ? "Video auswählen" : "Video ausgewählt – tippen zum Ändern"
        case .image: return pickedImageData == nil ? "Bild auswählen" : "Bild ausgewählt – tippen zum Ändern"
        case .text: return ""
        }
    }

    private func loadPicked(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        isLoadingMedia = true
        errorText = nil
        defer { isLoadingMedia = false }
        do {
            if kind == .video {
                guard let movie = try await item.loadTransferable(type: PickedVideo.self) else {
                    errorText = "Das Video konnte nicht geladen werden."
                    return
                }
                if let uid=auth.currentUser?.uid {pickedVideoURL=ComposerDraft.saveVideo(movie.url,uid)} else {pickedVideoURL=movie.url}
            } else {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    errorText = "Das Bild konnte nicht geladen werden."
                    return
                }
                pickedImageData = Self.downscaledJPEG(image, maxDimension: 1600)
                if let uid=auth.currentUser?.uid,let data=pickedImageData {ComposerDraft.saveImage(data,uid)}
            }
        } catch {
            errorText = "Laden fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    private func submit() {
        guard let user = auth.currentUser else { return }
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = self.category
        switch kind {
        case .video:
            guard let url = pickedVideoURL else { return }
            let working=FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString).mov")
            do {try FileManager.default.copyItem(at:url,to:working)} catch {errorText=featureText("Entwurf konnte nicht geöffnet werden.","Could not open your draft.");return}
            Task { await vm.uploadVideo(fileURL: working, category: category, caption: text, user: user) }
        case .image:
            let data = pickedImageData
            Task { await vm.createPost(category: category, type: .image, text: text, imageJpegData: data, user: user) }
        case .text:
            Task { await vm.createPost(category: category, type: .text, text: text, imageJpegData: nil, user: user) }
        }
        dismiss()
    }

    static func downscaledJPEG(_ image: UIImage, maxDimension: CGFloat) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else { return image.jpegData(compressionQuality: 0.85) }
        let scale = maxDimension / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
        return resized.jpegData(compressionQuality: 0.85)
    }
}
