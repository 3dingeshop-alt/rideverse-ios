import SwiftUI
import PhotosUI

/// Schritt 2 des Erstellen-Ablaufs: Vorschau, Titel mit Zähler, Fahrzeugkategorie, Kontingent und „Veröffentlichen“.
/// Zeigt nur an; Kontingent, Plus und Sponsor-Freigabe entscheidet der Server.
struct CreatePostDetailsStep: View {
    @ObservedObject var flow: UploadFlowModel
    @ObservedObject var vm: FeedViewModel
    @EnvironmentObject var auth: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false
    @State private var showSounds = false
    @FocusState private var captionFocused: Bool
    @State private var morePhotos: [PhotosPickerItem] = []

    private var uploadRunning: Bool {
        if case .working = vm.uploadState { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.m) {
                    mediaStrip
                    captionEditor
                    MentionSuggestions(text: $flow.caption)
                    chips
                    hashtagSuggestions
                    RVDivider()
                    if flow.kind == .video { editButton }
                    if flow.kind == .image { soundRow }
                    categoryEditor
                    RVDivider()
                    visibilityRow
                    if flow.kind == .video && !flow.onlyMe {
                        sponsorToggle
                        soundReuseToggle
                        quotaPanel
                        videoHints
                    }
                    if let error = flow.errorText { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                }
                .padding(RVSpacing.l)
            }
            VStack(spacing: RVSpacing.xs) {
                if uploadRunning && !flow.onlyMe {
                    Text(featureText("Ein anderer Upload läuft noch. Bitte warte, bis er fertig ist.", "Another upload is still running. Please wait until it finishes."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                }
                HStack(spacing: RVSpacing.m) {
                    RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Entwürfe", "Drafts"))) {
                        flow.saveCaption(uid: auth.currentUser?.uid)
                        dismiss()
                    }
                    RidiversePrimaryButton(title: LocalizedStringKey(flow.onlyMe ? featureText("Speichern", "Save") : featureText("Veröffentlichen", "Publish")),
                                           isEnabled: flow.canSubmit && (flow.onlyMe || !uploadRunning)) {
                        if let user = auth.currentUser { flow.submit(feed: vm, user: user) }
                        if flow.savedPrivately { RVHaptic.success(); dismiss() }
                    }
                }
            }
            .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
            .background(.ultraThinMaterial)
        }
        .fullScreenCover(isPresented: $showEditor) {
            if let source = flow.pickedVideoURL {
                VideoEditorView(url: source, onCancel: { showEditor = false }, onDone: { edited in
                    flow.applyEditedVideo(edited, uid: auth.currentUser?.uid)
                    showEditor = false
                })
            }
        }
        .sheet(isPresented: $showSounds) {
            VideoSoundPicker { url, title, _, _, creator in
                flow.soundFile = url
                flow.soundTitle = creator.isEmpty ? title : title + " · @" + creator
            }
        }
        .onChange(of: morePhotos) { items in
            guard !items.isEmpty else { return }
            Task { await add(items) }
        }
    }

    // MARK: Fotos, Ton, Sichtbarkeit

    @ViewBuilder
    private var mediaStrip: some View {
        if flow.kind == .image {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RVSpacing.s) {
                    ForEach(Array(([flow.pickedImageData].compactMap { $0 } + flow.extraImages).enumerated()), id: \.offset) { offset, data in
                        if let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 100, height: 132).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                                .allowsHitTesting(false)
                                .overlay(alignment: .topTrailing) {
                                    if offset > 0 {
                                        Button { flow.extraImages.remove(at: offset - 1) } label: {
                                            Image(systemName: "xmark.circle.fill").font(.title3).foregroundColor(.white).shadow(radius: 2)
                                        }
                                        .padding(RVSpacing.xs)
                                        .accessibilityLabel(featureText("Foto entfernen", "Remove photo"))
                                    }
                                }
                        }
                    }
                    if flow.extraImages.count < 9 {
                        PhotosPicker(selection: $morePhotos, maxSelectionCount: 9 - flow.extraImages.count, matching: .images) {
                            Image(systemName: "plus").font(.title2).foregroundColor(AppColor.textSecondary)
                                .frame(width: 100, height: 132)
                                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                        }
                        .accessibilityLabel(featureText("Weitere Fotos hinzufügen", "Add more photos"))
                    }
                }
            }
        } else {
            preview
        }
    }

    private func add(_ items: [PhotosPickerItem]) async {
        defer { morePhotos = [] }
        for item in items where flow.extraImages.count < 9 {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
               let small = CreatePostSheet.downscaledJPEG(image, maxDimension: 1600) {
                flow.extraImages.append(small)
            }
        }
    }

    private var hashtagsFull: Bool { UploadFlowLogic.hashtagCount(flow.caption) >= UploadFlowLogic.maxHashtags }

    private var chips: some View {
        HStack(spacing: RVSpacing.s) {
            chip("number") {
                if hashtagsFull { return }
                flow.caption += flow.caption.isEmpty || flow.caption.hasSuffix(" ") ? "#" : " #"; captionFocused = true
            }
            .opacity(hashtagsFull ? 0.4 : 1)
            .accessibilityLabel(featureText("Hashtag einfügen", "Insert hashtag"))
            chip("at") { flow.caption += flow.caption.isEmpty || flow.caption.hasSuffix(" ") ? "@" : " @"; captionFocused = true }
                .accessibilityLabel(featureText("Person erwähnen", "Mention someone"))
        }
    }

    /// Antippen hängt den Hashtag an; höchstens so viele, wie der Server erlaubt.
    private var hashtagSuggestions: some View {
        let used = UploadFlowLogic.hashtagCount(flow.caption)
        return VStack(alignment: .leading, spacing: RVSpacing.xs) {
            HStack {
                Text(featureText("Gerade verwendet", "Recently used"))
                    .font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                Spacer()
                Text("\(used)/\(UploadFlowLogic.maxHashtags) #")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundColor(used >= UploadFlowLogic.maxHashtags ? AppColor.accent : AppColor.textSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RVSpacing.s) {
                    ForEach(suggestedTags.filter { !flow.caption.localizedCaseInsensitiveContains($0) }, id: \.self) { tag in
                        let text = flow.caption.isEmpty || flow.caption.hasSuffix(" ") ? tag : " " + tag
                        let fits = used < UploadFlowLogic.maxHashtags
                            && (flow.kind != .video || flow.caption.count + text.count <= UploadFlowLogic.titleLimit)
                        RidiverseChip(title: tag, onDark: false) {
                            if fits { flow.caption += text; RVHaptic.light() }
                        }
                        .opacity(fits ? 1 : 0.4)
                    }
                }
            }
        }
    }

    private var suggestedTags: [String] {
        HashtagSuggestions.recent(vm.items.filter { vm.isVisible($0) }, fallback: fallbackTags)
    }

    private var fallbackTags: [String] {
        switch flow.category {
        case .simson: return ["#Simson", "#Zweitakt", "#RideVerse"]
        case .moped, .zuendapp, .hercules, .kreidler, .honda: return ["#Moped", "#Zweitakt", "#RideVerse"]
        case .eScooter: return ["#EScooter", "#Scooter", "#RideVerse"]
        case .eBike: return ["#MTB", "#Bike", "#RideVerse"]
        case .eMotorcycle: return ["#Bike", "#EBike", "#RideVerse"]
        default: return ["#RideVerse", "#Ride", "#Community"]
        }
    }

    private func chip(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                .frame(width: 36, height: 36)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
        }.buttonStyle(.plain)
    }

    private var soundRow: some View {
        HStack(spacing: RVSpacing.m) {
            Button { showSounds = true } label: {
                row("music.note", flow.soundFile == nil ? featureText("Sound hinzufügen", "Add sound") : flow.soundTitle, detail: "")
            }.buttonStyle(.plain)
            if flow.soundFile != nil {
                Button { flow.soundFile = nil; flow.soundTitle = "" } label: {
                    Image(systemName: "xmark").foregroundColor(AppColor.textSecondary).frame(width: 32, height: 32).contentShape(Rectangle())
                }.accessibilityLabel(featureText("Sound entfernen", "Remove sound"))
            }
        }
    }

    private var visibilityRow: some View {
        Menu {
            Button(featureText("Alle", "Everyone")) { flow.onlyMe = false }
            Button(featureText("Nur ich (bleibt auf diesem iPhone)", "Only me (stays on this iPhone)")) { flow.onlyMe = true }
        } label: {
            row(flow.onlyMe ? "lock" : "globe",
                flow.onlyMe ? featureText("Nur du kannst diesen Beitrag sehen", "Only you can see this post")
                            : featureText("Alle können diesen Beitrag sehen", "Everyone can see this post"),
                detail: flow.onlyMe ? featureText("Wird nicht hochgeladen.", "Is not uploaded.") : "")
        }
    }

    private func row(_ icon: String, _ title: String, detail: String) -> some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: icon).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundColor(AppColor.textSecondary) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundColor(AppColor.textSecondary)
        }
        .foregroundColor(AppColor.textPrimary)
        .padding(.vertical, RVSpacing.s)
        .contentShape(Rectangle())
    }

    // MARK: Vorschau

    @ViewBuilder
    private var preview: some View {
        if flow.kind == .video, let url = flow.pickedVideoURL {
            PickedVideoPreview(url: url)
        }
    }

    /// Ausschnitt, Tempo, Filter: das Ergebnis ersetzt das gewählte Video; der Upload bleibt unverändert.
    @ViewBuilder
    private var editButton: some View {
        if videoEditorEnabled, flow.pickedVideoURL != nil {
            RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Schneiden und bearbeiten", "Trim and edit"))) { showEditor = true }
        }
    }

    // MARK: Sponsor und Kontingent

    @ViewBuilder
    private var sponsorToggle: some View {
        if flow.canUseSponsorUpload {
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Toggle(featureText("Als Sponsor-Video veröffentlichen", "Publish as sponsor video"), isOn: $flow.publishAsSponsor)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
                Text(featureText("Wird vor der Veröffentlichung geprüft und im Feed als „Gesponsert“ gekennzeichnet.", "Reviewed before it is published and labelled “Sponsored” in the feed."))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
            }
        }
    }

    // MARK: Sound-Wiederverwendung (#73)

    @ViewBuilder
    private var soundReuseToggle: some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            if let sourceUsername = flow.soundSourceUsername {
                Text(featureText("Sound von @", "Sound by @") + sourceUsername)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            }
            Toggle(featureText("Andere dürfen meinen Ton verwenden", "Others may use my sound"), isOn: $flow.allowSoundReuse)
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).tint(AppColor.accent)
            Text(featureText("Wie bei TikTok: Andere können diesen Ton dann in eigenen Videos verwenden.", "Like on TikTok: others can then use this sound in their own videos."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }

    private var quotaPanel: some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            Text(quotaSummary)
            if flow.isSponsorUpload {
                if flow.sponsor.resetsAtEpochMillis > 0 {
                    Text(featureText("Gelöschte Videos zählen weiter. Zurücksetzung: ", "Deleted videos still count. Resets: ")
                         + Date(timeIntervalSince1970: Double(flow.sponsor.resetsAtEpochMillis) / 1000).formatted()).font(.caption)
                }
            } else if !flow.allowance.isEmpty && !flow.allowance.featureBool("isPlus") {
                Text(featureText("Gelöschte Videos zählen weiter. Zurücksetzung: ", "Deleted videos still count. Resets: ")
                     + Date(timeIntervalSince1970: flow.allowance.featureNumber("resetsAt") / 1000).formatted()).font(.caption)
            }
            if flow.allowanceFailed && !flow.isSponsorUpload {
                Button(featureText("Erneut laden", "Try again")) { Task { await flow.loadAllowance() } }.foregroundColor(AppColor.accent)
            }
        }
        .font(.subheadline).foregroundColor(AppColor.textSecondary)
    }

    private var quotaSummary: String {
        if flow.isSponsorUpload {
            let left = flow.sponsor.remaining, total = flow.sponsor.monthlyQuota
            return featureText("Sponsor-Kontingent: noch \(left) von \(total) Videos in diesem Monat", "Sponsor quota: \(left) of \(total) videos left this month")
        }
        if flow.allowance.isEmpty {
            return flow.allowanceFailed ? featureText("Upload-Limit konnte nicht geladen werden.", "Could not load your upload allowance.")
                                        : featureText("Verfügbares Kontingent wird geladen …", "Loading your upload allowance …")
        }
        if flow.allowance.featureBool("isPlus") { return featureText("Kein Tageslimit für Video-Uploads", "No daily upload limit") }
        let available = max(0, Int(flow.allowance.featureNumber("remaining")))
        if available == 0 { return NSLocalizedString("upload_quota_none_today", comment: "No free upload slots") }
        if available == 1 { return NSLocalizedString("upload_quota_one_today", comment: "One free upload slot") }
        return String(format: NSLocalizedString("upload_quota_remaining_today", comment: "Remaining free upload slots"), available)
    }

    // MARK: Felder

    private var categoryEditor: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("Fahrzeug-Kategorie", "Vehicle category")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            VehicleCategorySingleSelectRow(selected: $flow.category)
        }
    }

    private var captionEditor: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            HStack {
                Text(flow.kind == .video ? featureText("Titel", "Title") : featureText("Beschreibung", "Description"))
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Spacer()
                if flow.kind == .video {
                    Text("\(flow.caption.count)/\(UploadFlowLogic.titleLimit)").font(.caption.monospacedDigit()).foregroundColor(AppColor.textSecondary)
                }
            }
            TextField(captionPlaceholder, text: $flow.caption, axis: .vertical)
                .focused($captionFocused)
                .onChange(of: flow.caption) { value in
                    var next = UploadFlowLogic.limitingHashtags(value)
                    if flow.kind == .video && next.count > UploadFlowLogic.titleLimit { next = String(next.prefix(UploadFlowLogic.titleLimit)) }
                    if next != value { flow.caption = next }
                }
                .lineLimit(3...8)
                .padding(RVSpacing.m)
                .background(AppColor.fieldGlass, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .foregroundColor(AppColor.textPrimary)
            if let hint = UploadFlowLogic.captionHint(kind: flow.kind, caption: flow.caption) {
                Text(hint).font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Text(featureText("Dein Entwurf bleibt auf diesem Gerät für dein Konto gespeichert.", "Your draft stays saved on this device for your account."))
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }

    private var captionPlaceholder: String {
        switch flow.kind {
        case .text: return featureText("Was gibt’s Neues?", "What's new?")
        case .image: return featureText("Beschreibung (optional)", "Description (optional)")
        case .video: return featureText("Videotitel (Pflicht, max. 80 Zeichen)", "Video title (required, max. 80 characters)")
        }
    }

    // MARK: Hinweise

    @ViewBuilder
    private var videoHints: some View {
        if let user = auth.currentUser {
            let maxSeconds = vm.maxVideoSeconds(for: user, sponsored: flow.isSponsorUpload)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                HStack(spacing: RVSpacing.s) {
                    Text(String(format: NSLocalizedString("feed_max_video_length", comment: ""), maxSeconds))
                    if !user.longVideoEligible, !flow.isSponsorUpload, vm.plusMaxVideoSeconds > maxSeconds {
                        Text(featureText("Freischaltung: 50 Follower, 100 Likes, 5 Videos, Konto mind. 7 Tage alt", "Unlock: 50 followers, 100 likes, 5 videos, account at least 7 days old"))
                            .font(.caption).foregroundColor(AppColor.textSecondary)
                    }
                }
            }
            .font(.footnote).foregroundColor(AppColor.textSecondary)
        }
    }
}
