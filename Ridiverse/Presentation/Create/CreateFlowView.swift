import SwiftUI

/// Erstellen über „+“: Kamera oder Galerie → Bearbeiten → Veröffentlichen (`CreatePostSheet`).
/// Upload, Kontingente und Veröffentlichung bleiben unverändert.
struct CreateFlowView: View {
    @ObservedObject var vm: FeedViewModel
    let user: User
    private let reuseSound: ChosenSound?
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case camera, gallery, editor, publish }

    @State private var stage: Stage = .camera
    @State private var editorSource: Stage = .camera
    @State private var preset: UploadPreset?
    @State private var clips: [RecordedClip] = []
    @StateObject private var studio = StudioModel()
    @State private var prepared = false
    @State private var problem: String?

    init(vm: FeedViewModel, user: User, reuseSoundURL: URL? = nil, reuseSoundTitle: String = "",
        reuseSoundSourceVideoId: String? = nil, reuseSoundSourceUid: String? = nil, reuseSoundSourceUsername: String? = nil) {
        self.vm = vm
        self.user = user
        reuseSound = reuseSoundURL.map {
            ChosenSound(url: $0, title: reuseSoundTitle, videoId: reuseSoundSourceVideoId, uid: reuseSoundSourceUid, username: reuseSoundSourceUsername)
        }
    }

    private var defaultCategory: VehicleCategory { user.vehicleCategories.first ?? .eScooter }
    private var longAllowed: Bool { user.longVideoEligible || user.isPlus }

    var body: some View {
        Group {
            switch stage {
            case .camera:
                CameraScreen(
                    isPlus: longAllowed,
                    user: user,
                    hasDraft: ComposerDraft.video(user.uid) != nil || ComposerDraft.image(user.uid) != nil,
                    sound: $studio.sound,
                    clips: $clips,
                    onClose: { dismiss() },
                    onDone: { studio.open(recorded: clips); edit(from: .camera) },
                    onPhoto: { data in studio.open(photo: data); edit(from: .camera) },
                    onGallery: { stage = .gallery },
                    onText: { publish(.text) },
                    onDraft: { preset = nil; stage = .publish })
            case .gallery:
                GalleryScreen(
                    onClose: { stage = .camera },
                    onVideo: { url in Task { await studio.open(video: url); edit(from: .gallery) } },
                    onPhoto: { data in studio.open(photo: data); edit(from: .gallery) })
            case .editor:
                StudioScreen(
                    model: studio,
                    maxSeconds: Double(longAllowed ? ShortVideo.plusMaxDurationSeconds : ShortVideo.freeMaxDurationSeconds),
                    onBack: { stage = editorSource },
                    onNext: { publish($0) },
                    onStoryDone: { dismiss() })
            case .publish:
                CreatePostSheet(vm: vm, defaultCategory: defaultCategory, preset: preset,
                                onBack: { stage = (preset == nil || preset == .text) ? .camera : .editor },
                                onEditVideo: { url in Task { await editVideo(url) } },
                                sound: preset == nil || preset == .text ? nil : studio.sound)
            }
        }
        .rideverseAppearance()
        .alert(featureText("Entwurf", "Draft"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
        .onAppear {
            guard !prepared else { return }
            prepared = true
            studio.sound = reuseSound
        }
    }

    private func edit(from source: Stage) {
        editorSource = source
        stage = .editor
    }

    private func publish(_ value: UploadPreset) {
        preset = value
        stage = .publish
    }

    /// „Bearbeiten“ aus der Beschreibung. Frisch bearbeitete Videos öffnen sich mit allen Schritten wieder; ein gespeicherter Entwurf
    /// wird vorher kopiert, weil das neue Ergebnis seine Datei ersetzt.
    private func editVideo(_ url: URL) async {
        if case .video = preset { stage = .editor; return }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("draft-\(UUID().uuidString).mov")
        do { try FileManager.default.copyItem(at: url, to: copy) } catch {
            if case .storage = MediaProblem(error) {
                problem = featureText("Dein iPhone hat zu wenig freien Speicher, um den Entwurf zu öffnen. Mach etwas Platz und versuche es noch einmal. Der Entwurf bleibt erhalten.",
                                      "Your iPhone does not have enough free storage to open the draft. Free up some space and try again. The draft is kept.")
            } else {
                problem = featureText("Der Entwurf konnte nicht geöffnet werden. Du kannst ihn trotzdem so veröffentlichen, wie er ist.",
                                      "The draft could not be opened. You can still publish it as it is.")
            }
            return
        }
        clips = []
        await studio.open(video: copy)
        edit(from: .camera)
    }
}
