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
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("Art", selection: $kind) {
                            ForEach(Kind.allCases) { kind in Text(kind.rawValue).tag(kind) }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: kind) { _ in
                            pickerItem = nil
                            errorText = nil
                        }

                        if kind != .text {
                            PhotosPicker(
                                selection: $pickerItem,
                                matching: kind == .video ? PHPickerFilter.videos : PHPickerFilter.images
                            ) {
                                HStack(spacing: 10) {
                                    Image(systemName: kind == .video ? "video.badge.plus" : "photo.badge.plus")
                                    Text(selectionLabel).lineLimit(1)
                                    Spacer()
                                    if isLoadingMedia { ProgressView().tint(AppColor.volt) }
                                }
                                .foregroundColor(AppColor.onDark)
                                .padding(14)
                                .background(AppColor.surfaceDarkAlt)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .onChange(of: pickerItem) { newItem in
                                Task { await loadPicked(newItem) }
                            }

                            if let data = pickedImageData, let image = UIImage(data: data) {
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(height: 200)
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }

                        if kind == .video {
                            VStack(alignment:.leading,spacing:6) {
                                if allowance.isEmpty {Text(allowanceFailed ? featureText("Upload-Limit konnte nicht geladen werden. Bitte erneut öffnen.","Could not load your upload allowance. Please reopen."):featureText("Verfügbares Kontingent wird geladen …","Loading your upload allowance …"))}
                                else if allowance.featureBool("isPlus") {Text(featureText("Plus · kein Tageslimit für Video-Uploads","Plus · no daily video upload limit"))}
                                else {Text(featureText("Heute noch verfügbar: ","Remaining today: ")+String(Int(allowance.featureNumber("remaining")))+" / "+String(Int(allowance.featureNumber("dailyLimit"))));Text(featureText("Gelöschte Videos zählen weiter. Zurücksetzung: ","Deleted videos still count. Resets: ")+Date(timeIntervalSince1970:allowance.featureNumber("resetsAt")/1000).formatted()).font(.caption)}
                            }.font(.subheadline).foregroundColor(AppColor.onDarkMuted)
                        }
                        Text(featureText("Dein Entwurf bleibt auf diesem Gerät für dein Konto gespeichert.","Your draft stays saved on this device for your account.")).font(.caption).foregroundColor(AppColor.onDarkMuted)
                        Text("Fahrzeug-Kategorie")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppColor.onDarkMuted)
                        VehicleCategorySingleSelectRow(selected: $category)

                        TextField(kind == .text ? "Was gibt's Neues?" : kind == .video ? "Videotitel (Pflicht, max. 80 Zeichen)" : "Beschreibung (optional)", text: $caption, axis: .vertical)
                            .onChange(of: caption) { value in if kind == .video && value.count > 80 { caption = String(value.prefix(80)) } }
                            .lineLimit(3...8)
                            .padding(14)
                            .background(AppColor.surfaceDarkAlt)
                            .foregroundColor(AppColor.onDark)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        if let errorText {
                            Text(errorText).font(.footnote).foregroundColor(AppColor.error)
                        }

                        if kind == .video, let user = auth.currentUser {
                            let limit = user.isPlus ? ShortVideo.plusMaxDurationSeconds : ShortVideo.freeMaxDurationSeconds
                            let maxLengthText = String(format: NSLocalizedString("feed_max_video_length", comment: "Maximum video duration"), limit)
                            Text(user.isPlus ? "\(maxLengthText) (Plus)" : maxLengthText)
                                .font(.footnote)
                                .foregroundColor(AppColor.onDarkMuted)
                        }
                        if kind == .video {
                            Text("Bis zu 3 Hashtags; Vorschlag: #EScooter  #Xiaomi  #RideVerse")
                                .font(.footnote)
                                .foregroundColor(AppColor.onDarkMuted)
                        }

                        RidiversePrimaryButton(title: "Veröffentlichen", isEnabled: canSubmit) {
                            submit()
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Neuer Beitrag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let uid=auth.currentUser?.uid {caption=ComposerDraft.caption(uid);pickedVideoURL=ComposerDraft.video(uid);pickedImageData=ComposerDraft.image(uid)}
            do {allowance=(try await Functions.functions(region:"europe-west3").httpsCallable("getShortUploadAllowance").call()).data as? [String:Any] ?? [:]} catch {allowanceFailed=true}
        }
        .onChange(of:caption) {value in if let uid=auth.currentUser?.uid {ComposerDraft.saveCaption(value,uid)}}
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
