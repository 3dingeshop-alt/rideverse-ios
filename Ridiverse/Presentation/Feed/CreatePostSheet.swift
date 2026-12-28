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

/// Letzter Teil des Erstellen-Ablaufs nach Kamera und Bearbeitung: Beschreibung (Vorschau, Titel, Kategorie, Kontingent) und
/// Veröffentlichen (Fortschritt, Fehler mit „Erneut versuchen“). Der Entwurf bleibt gespeichert. Spiegel zu Android `FeedUpload.kt`.
/// Die Schritte liegen in `CreatePostDetailsStep` und `CreatePostPublishStep`; das Hochladen bleibt im `FeedViewModel`.
struct CreatePostSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var auth: AuthViewModel
    @ObservedObject var vm: FeedViewModel
    @StateObject private var flow: UploadFlowModel
    private let preset: UploadPreset?
    private let sound: ChosenSound?
    /// „Zurück“ führt zur Kamera bzw. Bearbeitung.
    private let onBack: () -> Void
    private let onEditVideo: (URL) -> Void

    init(vm: FeedViewModel, defaultCategory: VehicleCategory, preset: UploadPreset?, onBack: @escaping () -> Void,
         onEditVideo: @escaping (URL) -> Void, sound: ChosenSound?) {
        self.vm = vm
        self.sound = sound
        self.preset = preset
        self.onBack = onBack
        self.onEditVideo = onEditVideo
        _flow = StateObject(wrappedValue: UploadFlowModel(defaultCategory: defaultCategory,
            soundSourceVideoId: sound?.videoId, soundSourceUid: sound?.uid, soundSourceUsername: sound?.username))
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
                case .details: CreatePostDetailsStep(flow: flow, vm: vm, onEditVideo: onEditVideo)
                case .publish: CreatePostPublishStep(flow: flow, vm: vm, onClose: close)
                }
            }
        }
        .rideverseAppearance()
        .task {
            if let preset { flow.apply(preset, uid: auth.currentUser?.uid) } else { flow.loadDraft(uid: auth.currentUser?.uid) }
            if flow.kind == .image, let sound { flow.soundFile = sound.url; flow.soundTitle = sound.title }
            await flow.loadServerState()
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
                    Text(featureText("Schritt \(flow.step.rawValue) von 2", "Step \(flow.step.rawValue) of 2"))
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
        case .details:
            Button(action: onBack) {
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
