import SwiftUI

/// Erstellen über „+“: Kamera → (Galerie) → Bearbeiten → bestehender Veröffentlichen-Schritt (`CreatePostSheet`).
/// Upload, Kontingente und Veröffentlichung bleiben unverändert.
struct CreateFlowView: View {
    @ObservedObject var vm: FeedViewModel
    let user: User
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case camera, gallery, editor, publish }

    @State private var stage: Stage = .camera
    @State private var media: CreateMedia = .photo(Data())
    @State private var editorSource: Stage = .camera
    @State private var preset: UploadPreset?
    @State private var soundURL: URL?
    @State private var soundTitle = ""
    /// Woher der aktuell gewählte Sound stammt (Sound-Wiederverwendung wie TikTok, #73): zunächst aus
    /// „Diesen Sound verwenden“ übernommen, kann aber auch über die Soundbibliothek neu gesetzt werden.
    @State private var soundSourceVideoId: String?
    @State private var soundSourceUid: String?
    @State private var soundSourceUsername: String?
    @State private var samples: [RideStickerSample] = []

    init(vm: FeedViewModel, user: User, reuseSoundURL: URL? = nil, reuseSoundTitle: String = "",
        reuseSoundSourceVideoId: String? = nil, reuseSoundSourceUid: String? = nil, reuseSoundSourceUsername: String? = nil) {
        self.vm = vm
        self.user = user
        _soundURL = State(initialValue: reuseSoundURL)
        _soundTitle = State(initialValue: reuseSoundTitle)
        _soundSourceVideoId = State(initialValue: reuseSoundSourceVideoId)
        _soundSourceUid = State(initialValue: reuseSoundSourceUid)
        _soundSourceUsername = State(initialValue: reuseSoundSourceUsername)
    }

    private var defaultCategory: VehicleCategory { user.vehicleCategories.first ?? .eScooter }

    var body: some View {
        Group {
            switch stage {
            case .camera:
                CameraScreen(
                    isPlus: user.longVideoEligible || user.isPlus,
                    user: user,
                    hasDraft: ComposerDraft.video(user.uid) != nil || ComposerDraft.image(user.uid) != nil,
                    soundURL: $soundURL,
                    soundTitle: $soundTitle,
                    soundSourceVideoId: $soundSourceVideoId,
                    soundSourceUid: $soundSourceUid,
                    soundSourceUsername: $soundSourceUsername,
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
                    soundSourceVideoId: $soundSourceVideoId,
                    soundSourceUid: $soundSourceUid,
                    soundSourceUsername: $soundSourceUsername,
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
                                soundSourceVideoId: soundSourceVideoId, soundSourceUid: soundSourceUid, soundSourceUsername: soundSourceUsername,
                                soundFile: soundURL, soundTitle: soundTitle)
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
