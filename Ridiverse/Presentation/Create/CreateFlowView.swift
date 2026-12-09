import SwiftUI

/// Erstellen über „+“: Kamera → (Galerie) → Bearbeiten → bestehender Veröffentlichen-Schritt (`CreatePostSheet`).
/// Upload, Kontingente und Veröffentlichung bleiben unverändert.
struct CreateFlowView: View {
    @ObservedObject var vm: FeedViewModel
    let user: User
    /// Übernommen aus „Diesen Sound verwenden“ (Sound-Wiederverwendung wie TikTok, #73): der Ton des Quellvideos
    /// ist hier bereits als lokale Datei vorbereitet; nur die Quelle wird bis zur Veröffentlichung mitgeführt.
    var reuseSoundSourceVideoId: String? = nil
    var reuseSoundSourceUid: String? = nil
    var reuseSoundSourceUsername: String? = nil
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case camera, gallery, editor, publish }

    @State private var stage: Stage = .camera
    @State private var media: CreateMedia = .photo(Data())
    @State private var editorSource: Stage = .camera
    @State private var preset: UploadPreset?
    @State private var soundURL: URL?
    @State private var soundTitle = ""
    @State private var samples: [RideStickerSample] = []

    init(vm: FeedViewModel, user: User, reuseSoundURL: URL? = nil, reuseSoundTitle: String = "",
        reuseSoundSourceVideoId: String? = nil, reuseSoundSourceUid: String? = nil, reuseSoundSourceUsername: String? = nil) {
        self.vm = vm
        self.user = user
        self.reuseSoundSourceVideoId = reuseSoundSourceVideoId
        self.reuseSoundSourceUid = reuseSoundSourceUid
        self.reuseSoundSourceUsername = reuseSoundSourceUsername
        _soundURL = State(initialValue: reuseSoundURL)
        _soundTitle = State(initialValue: reuseSoundTitle)
    }

    private var defaultCategory: VehicleCategory { user.vehicleCategories.first ?? .eScooter }

    var body: some View {
        Group {
            switch stage {
            case .camera:
                CameraScreen(
                    isPlus: user.isPlus,
                    hasDraft: ComposerDraft.video(user.uid) != nil || ComposerDraft.image(user.uid) != nil,
                    soundURL: $soundURL,
                    soundTitle: $soundTitle,
                    onClose: { dismiss() },
                    onVideo: { url, recorded in samples = recorded; edit(.video(url), from: .camera) },
                    onPhoto: { data in samples = []; edit(.photo(data), from: .camera) },
                    onGallery: { stage = .gallery },
                    onText: { publish(.text) },
                    onDraft: { preset = nil; stage = .publish })
            case .gallery:
                GalleryScreen(
                    onClose: { stage = .camera },
                    onVideo: { url in samples = []; edit(.video(url), from: .gallery) },
                    onPhoto: { data in samples = []; edit(.photo(data), from: .gallery) })
            case .editor:
                ClipEditorScreen(
                    media: $media,
                    soundURL: $soundURL,
                    soundTitle: $soundTitle,
                    samples: $samples,
                    onBack: { stage = editorSource },
                    onNext: { result in
                        switch result {
                        case .video(let url): publish(.video(url))
                        case .photo(let data): publish(.image(data))
                        }
                    },
                    onStoryDone: { dismiss() })
            case .publish:
                CreatePostSheet(vm: vm, defaultCategory: defaultCategory, preset: preset,
                                onBackToEditor: { stage = (preset == nil || preset == .text) ? .camera : .editor },
                                soundSourceVideoId: reuseSoundSourceVideoId, soundSourceUid: reuseSoundSourceUid, soundSourceUsername: reuseSoundSourceUsername)
            }
        }
        .rideverseAppearance()
    }

    private func edit(_ value: CreateMedia, from source: Stage) {
        media = value
        editorSource = source
        stage = .editor
    }

    private func publish(_ value: UploadPreset) {
        preset = value
        stage = .publish
    }
}
