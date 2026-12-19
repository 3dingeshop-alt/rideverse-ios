import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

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

/// Erstellen-Ablauf im Stil von TikTok in drei Schritten: Auswahl, Beschreibung (Vorschau, Titel, Kategorie, Kontingent),
/// Veröffentlichen (Fortschritt, Fehler mit „Erneut versuchen“). Der Entwurf bleibt gespeichert. Spiegel zu Android `FeedUpload.kt`.
/// Die Schritte liegen in `CreatePostDetailsStep` und `CreatePostPublishStep`; das Hochladen bleibt im `FeedViewModel`.
struct CreatePostSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var auth: AuthViewModel
    @ObservedObject var vm: FeedViewModel
    @StateObject private var flow: UploadFlowModel
    private let preset: UploadPreset?
    private let soundFile: URL?
    private let soundTitle: String
    /// „Zurück“ im Beschreibungs-Schritt führt zur Kamera bzw. Bearbeitung statt zur alten Auswahl.
    private let onBackToEditor: (() -> Void)?

    init(vm: FeedViewModel, defaultCategory: VehicleCategory, preset: UploadPreset? = nil, onBackToEditor: (() -> Void)? = nil,
        soundSourceVideoId: String? = nil, soundSourceUid: String? = nil, soundSourceUsername: String? = nil,
        soundFile: URL? = nil, soundTitle: String = "") {
        self.vm = vm
        self.soundFile = soundFile
        self.soundTitle = soundTitle
        self.preset = preset
        self.onBackToEditor = onBackToEditor
        _flow = StateObject(wrappedValue: UploadFlowModel(defaultCategory: defaultCategory,
            soundSourceVideoId: soundSourceVideoId, soundSourceUid: soundSourceUid, soundSourceUsername: soundSourceUsername))
    }

    private var isPublishing: Bool {
        if case .working = vm.uploadState { return true }
        return false
    }

    var body: some View {
        ZStack {
            RVBackdrop().ignoresSafeArea()
            VStack(spacing: 0) {
                header
                switch flow.step {
                case .select: UploadSelectionStep(flow: flow)
                case .details: CreatePostDetailsStep(flow: flow, vm: vm)
                case .publish: CreatePostPublishStep(flow: flow, vm: vm, onClose: close)
                }
            }
        }
        .rideverseAppearance()
        .task {
            if let preset { flow.apply(preset, uid: auth.currentUser?.uid) }
            if flow.kind == .image, let soundFile { flow.soundFile = soundFile; flow.soundTitle = soundTitle }
            await flow.loadDraftAndAllowance(uid: auth.currentUser?.uid)
            // Entwurf aus der Kamera: direkt zur Beschreibung.
            if preset == nil && onBackToEditor != nil && flow.step == .select && flow.canLeaveSelection {
                flow.kind = flow.pickedVideoURL != nil ? .video : .image
                flow.step = .details
            }
        }
        .onChange(of: flow.caption) { _ in flow.saveCaption(uid: auth.currentUser?.uid) }
    }

    // MARK: Kopfleiste

    private var header: some View {
        VStack(spacing: RVSpacing.s) {
            HStack {
                leadingButton.frame(minWidth: 80, alignment: .leading)
                Spacer(minLength: 0)
                VStack(spacing: 2) {
                    Text(featureText("Neuer Beitrag", "New post")).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    Text(featureText("Schritt \(flow.step.rawValue) von 3", "Step \(flow.step.rawValue) of 3"))
                        .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Color.clear.frame(width: 80, height: 1)
            }
            HStack(spacing: RVSpacing.xs) {
                ForEach(UploadStep.allCases, id: \.rawValue) { step in
                    Capsule().fill(step.rawValue <= flow.step.rawValue ? AppColor.accent : AppColor.separator).frame(height: 3)
                }
            }
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.top, RVSpacing.s)
        .padding(.bottom, RVSpacing.s)
    }

    @ViewBuilder
    private var leadingButton: some View {
        switch flow.step {
        case .select:
            Button(featureText("Abbrechen", "Cancel")) { close() }.foregroundColor(AppColor.accent)
        case .details:
            Button { if let onBackToEditor { onBackToEditor() } else { flow.step = .select } } label: {
                Label(featureText("Zurück", "Back"), systemImage: "chevron.left").labelStyle(.titleAndIcon)
            }.foregroundColor(AppColor.accent)
        case .publish:
            if !isPublishing, case .failure = vm.uploadState {
                Button(featureText("Zurück", "Back")) { vm.resetUploadState(); flow.step = .details }.foregroundColor(AppColor.accent)
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
    }

    /// Schließt den Ablauf. Ein Fehlerzustand wird mitgenommen, damit der Feed ihn nicht noch einmal meldet;
    /// ein laufender Upload läuft im Hintergrund weiter (der Feed meldet danach das Ergebnis).
    private func close() {
        if case .failure = vm.uploadState { vm.resetUploadState() }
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

/// Schritt 1: Art wählen und Medium aus der Galerie holen. Nach der Auswahl geht es automatisch zur Beschreibung.
private struct UploadSelectionStep: View {
    @ObservedObject var flow: UploadFlowModel
    @EnvironmentObject var auth: AuthViewModel
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    Picker(featureText("Art", "Type"), selection: $flow.kind) {
                        ForEach(UploadKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: flow.kind) { _ in pickerItem = nil; flow.errorText = nil }
                    if flow.kind != .text { mediaPicker } else { textInfo }
                    if let error = flow.errorText { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                    if flow.canLeaveSelection && flow.kind != .text {
                        Text(featureText("Auswahl oder Entwurf vorhanden – du kannst direkt weitermachen.", "Selection or draft available – you can continue right away."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                }
                .padding(RVSpacing.l)
            }
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Weiter", "Next")), isEnabled: flow.canLeaveSelection) { flow.step = .details }
                .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
        }
    }

    private var mediaPicker: some View {
        PhotosPicker(selection: $pickerItem, matching: flow.kind == .video ? PHPickerFilter.videos : PHPickerFilter.images) {
            VStack(spacing: RVSpacing.s) {
                if flow.isLoadingMedia { ProgressView().tint(AppColor.accent) }
                else {
                    Image(systemName: flow.kind == .video ? "video.badge.plus" : "photo.badge.plus")
                        .font(.title2.weight(.semibold)).foregroundColor(AppColor.onBrand)
                        .frame(width: 56, height: 56).background(AppColor.brandGradient, in: Circle())
                }
                Text(selectionLabel).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(2).multilineTextAlignment(.center)
                Text(flow.kind == .video ? featureText("Hochformat empfohlen", "Portrait recommended") : featureText("Wird automatisch verkleinert, ohne Standortdaten", "Resized automatically, without location data"))
                    .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            }
            .padding(RVSpacing.l)
            .frame(maxWidth: .infinity, minHeight: 180)
            .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
        }
        .onChange(of: pickerItem) { value in
            guard value != nil else { return }
            Task { await flow.loadPicked(value, uid: auth.currentUser?.uid); pickerItem = nil }
        }
    }

    private var textInfo: some View {
        Text(featureText("Schreibe im nächsten Schritt deinen Text und wähle die Fahrzeugkategorie.", "Write your text in the next step and choose the vehicle category."))
            .font(.subheadline).foregroundColor(AppColor.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var selectionLabel: String {
        switch flow.kind {
        case .video: return flow.pickedVideoURL == nil ? featureText("Video auswählen", "Choose a video") : featureText("Video ausgewählt – tippen zum Ändern", "Video selected – tap to change")
        case .image: return flow.pickedImageData == nil ? featureText("Bild auswählen", "Choose an image") : featureText("Bild ausgewählt – tippen zum Ändern", "Image selected – tap to change")
        case .text: return ""
        }
    }
}
