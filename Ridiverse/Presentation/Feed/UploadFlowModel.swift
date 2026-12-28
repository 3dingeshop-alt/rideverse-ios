import SwiftUI
import PhotosUI
import FirebaseFunctions

/// Zustand des Erstellen-Ablaufs (Auswahl, Beschreibung, Veröffentlichen). Hält Entwurf, Kontingent und Sponsor-Status;
/// das eigentliche Hochladen übernimmt weiter `FeedViewModel` (bestehende Upload-Logik, kein neuer Server-Weg).
@MainActor
final class UploadFlowModel: ObservableObject {
    @Published var step: UploadStep = .select
    @Published var kind: UploadKind = .video
    @Published var category: VehicleCategory
    @Published var caption = ""
    @Published var pickedVideoURL: URL?
    @Published var pickedImageData: Data?
    @Published var isLoadingMedia = false
    @Published var errorText: String?
    @Published var allowance: [String: Any] = [:]
    @Published var allowanceFailed = false
    @Published var sponsor = SponsorStatus.notSponsor
    @Published var publishAsSponsor = false
    /// Sound-Wiederverwendung (wie TikTok): ob andere später den Ton dieses Videos verwenden dürfen (Standard: ja),
    /// und – falls dieses Video den Ton eines anderen Videos übernommen hat – dessen Quelle zur Anzeige.
    @Published var allowSoundReuse = true
    let soundSourceVideoId: String?
    let soundSourceUid: String?
    let soundSourceUsername: String?
    /// „Nur ich“: bleibt auf dem Gerät, ohne Kontingent und ohne Server.
    @Published var onlyMe = false
    @Published var extraImages: [Data] = []
    @Published var soundFile: URL?
    @Published var soundTitle = ""
    @Published var savedPrivately = false

    /// Der Entwurf wurde schon geladen (nicht bei jedem Schritt neu lesen).
    private var draftLoaded = false

    init(defaultCategory: VehicleCategory, soundSourceVideoId: String? = nil, soundSourceUid: String? = nil, soundSourceUsername: String? = nil) {
        _category = Published(initialValue: defaultCategory)
        self.soundSourceVideoId = soundSourceVideoId
        self.soundSourceUid = soundSourceUid
        self.soundSourceUsername = soundSourceUsername
    }

    /// Nur freigegebene Sponsoren sehen den Sponsor-Weg; Kontingent und Freigabe prüft der Server.
    var canUseSponsorUpload: Bool { sponsor.isSponsor && sponsor.approved }
    var isSponsorUpload: Bool { kind == .video && publishAsSponsor && canUseSponsorUpload }

    var canLeaveSelection: Bool {
        UploadFlowLogic.canLeaveSelection(kind: kind, hasVideo: pickedVideoURL != nil, hasImage: pickedImageData != nil, isLoadingMedia: isLoadingMedia)
    }

    /// Alle Bedingungen für „Veröffentlichen“ (ohne laufenden Upload; den prüft die Ansicht über den `FeedViewModel`).
    var canSubmit: Bool {
        if onlyMe { return canLeaveSelection }
        guard canLeaveSelection, UploadFlowLogic.captionIsValid(kind: kind, caption: caption) else { return false }
        guard kind == .video else { return true }
        if isSponsorUpload { return sponsor.canUpload }
        return UploadFlowLogic.hasFreeVideoQuota(allowance: allowance)
    }

    // MARK: Vorgabe aus Kamera/Bearbeitung

    func apply(_ preset: UploadPreset, uid: String?) {
        if let uid { caption = ComposerDraft.caption(uid) }
        draftLoaded = true
        switch preset {
        case .video(let url):
            kind = .video
            if let uid { pickedVideoURL = ComposerDraft.saveVideo(url, uid) ?? url } else { pickedVideoURL = url }
        case .image(let data):
            kind = .image
            pickedImageData = data
            if let uid { ComposerDraft.saveImage(data, uid) }
        case .text:
            kind = .text
        }
        step = .details
    }

    // MARK: Laden

    func loadDraftAndAllowance(uid: String?) async {
        if !draftLoaded, let uid {
            draftLoaded = true
            caption = ComposerDraft.caption(uid)
            pickedVideoURL = ComposerDraft.video(uid)
            pickedImageData = ComposerDraft.image(uid)
        }
        await loadAllowance()
        await loadSponsor()
    }

    func loadAllowance() async {
        allowanceFailed = false
        do {
            let result = try await Functions.functions(region: "europe-west3").httpsCallable("getShortUploadAllowance").call()
            allowance = result.data as? [String: Any] ?? [:]
        } catch { allowanceFailed = true }
    }

    func loadSponsor(forceRefresh: Bool = false) async {
        // Ein Fehler blendet den Sponsor-Weg nur aus; der normale Upload bleibt davon unberührt.
        sponsor = (try? await SponsorRepository.shared.status(forceRefresh: forceRefresh)) ?? SponsorStatus.notSponsor
        if !canUseSponsorUpload { publishAsSponsor = false }
    }

    // MARK: Auswahl

    func loadPicked(_ item: PhotosPickerItem?, uid: String?) async {
        guard let item else { return }
        isLoadingMedia = true
        errorText = nil
        defer { isLoadingMedia = false }
        do {
            if kind == .video {
                guard let movie = try await item.loadTransferable(type: PickedVideo.self) else {
                    errorText = featureText("Das Video konnte nicht geladen werden.", "Could not load the video.")
                    return
                }
                if let uid { pickedVideoURL = ComposerDraft.saveVideo(movie.url, uid) ?? movie.url } else { pickedVideoURL = movie.url }
            } else {
                guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    errorText = featureText("Das Bild konnte nicht geladen werden.", "Could not load the image.")
                    return
                }
                pickedImageData = CreatePostSheet.downscaledJPEG(image, maxDimension: 1600)
                if let uid, let data = pickedImageData { ComposerDraft.saveImage(data, uid) }
            }
            // Wie bei TikTok: Nach der Auswahl geht es direkt mit der Beschreibung weiter.
            step = .details
        } catch {
            errorText = featureText("Laden fehlgeschlagen: ", "Loading failed: ") + error.localizedDescription
        }
    }

    func saveCaption(uid: String?) {
        if let uid { ComposerDraft.saveCaption(caption, uid) }
    }

    func applyEditedVideo(_ edited: URL, uid: String?) {
        if let uid { pickedVideoURL = ComposerDraft.saveVideo(edited, uid) ?? edited } else { pickedVideoURL = edited }
    }

    // MARK: Veröffentlichen

    /// Startet das Hochladen über den `FeedViewModel` und wechselt zum Schritt „Veröffentlichen“. Der Entwurf bleibt gespeichert,
    /// bis der Upload gelungen ist; bei einem Fehler genügt „Erneut versuchen“.
    func submit(feed: FeedViewModel, user: User) {
        guard canSubmit else { return }
        if case .working = feed.uploadState { return }
        let text = UploadFlowLogic.trimmed(caption)
        let category = self.category
        errorText = nil
        if onlyMe {
            do {
                try PrivatePostStore.save(uid: user.uid, caption: text, video: kind == .video ? pickedVideoURL : nil,
                    images: kind == .image ? [pickedImageData].compactMap { $0 } + extraImages : [],
                    sound: kind == .image ? soundFile : nil)
                ComposerDraft.clear(user.uid)
                savedPrivately = true
            } catch {
                errorText = featureText("Speichern auf dem Gerät fehlgeschlagen: ", "Saving on this device failed: ") + error.localizedDescription
            }
            return
        }
        let draftStamp = ComposerDraft.stamp(user.uid)
        switch kind {
        case .video:
            guard let url = pickedVideoURL else { return }
            let working = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString).mov")
            do { try FileManager.default.copyItem(at: url, to: working) } catch {
                errorText = featureText("Entwurf konnte nicht geöffnet werden.", "Could not open your draft.")
                return
            }
            let sponsored = isSponsorUpload
            feed.uploadState = .working(featureText("Wird vorbereitet …", "Preparing …"))
            Task { await feed.uploadVideo(fileURL: working, category: category, caption: text, user: user, sponsored: sponsored,
                allowSoundReuse: allowSoundReuse, soundSourceVideoId: soundSourceVideoId, soundSourceUid: soundSourceUid, soundSourceUsername: soundSourceUsername, draftStamp: draftStamp) }
        case .image:
            let data = pickedImageData
            feed.uploadState = .working(featureText("Wird vorbereitet …", "Preparing …"))
            Task { await feed.createPost(category: category, type: .image, text: text, imageJpegData: data, user: user,
                extraImages: extraImages, soundFile: soundFile, soundTitle: soundTitle, draftStamp: draftStamp) }
        case .text:
            feed.uploadState = .working(featureText("Wird vorbereitet …", "Preparing …"))
            Task { await feed.createPost(category: category, type: .text, text: text, imageJpegData: nil, user: user, draftStamp: draftStamp) }
        }
        step = .publish
    }
}
