import SwiftUI

/// Schritt 2 des Erstellen-Ablaufs: Vorschau, Titel mit Zähler, Fahrzeugkategorie, Kontingent und „Veröffentlichen“.
/// Zeigt nur an; Kontingent, Plus und Sponsor-Freigabe entscheidet der Server.
struct CreatePostDetailsStep: View {
    @ObservedObject var flow: UploadFlowModel
    @ObservedObject var vm: FeedViewModel
    @EnvironmentObject var auth: AuthViewModel
    @State private var showEditor = false
    @State private var showPlusInfo = false

    private var uploadRunning: Bool {
        if case .working = vm.uploadState { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    preview
                    if flow.kind == .video {
                        editButton
                        sponsorToggle
                        soundReuseToggle
                        quotaPanel
                    }
                    categoryEditor
                    captionEditor
                    if let error = flow.errorText { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                    if flow.kind == .video { videoHints }
                }
                .padding(RVSpacing.l)
            }
            VStack(spacing: RVSpacing.xs) {
                if uploadRunning {
                    Text(featureText("Ein anderer Upload läuft noch. Bitte warte, bis er fertig ist.", "Another upload is still running. Please wait until it finishes."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                }
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Veröffentlichen", "Publish")), isEnabled: flow.canSubmit && !uploadRunning) {
                    if let user = auth.currentUser { flow.submit(feed: vm, user: user) }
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
        .sheet(isPresented: $showPlusInfo) { PlusUpsellSheet(reason: .general) }
    }

    // MARK: Vorschau

    @ViewBuilder
    private var preview: some View {
        if flow.kind == .video, let url = flow.pickedVideoURL {
            PickedVideoPreview(url: url)
        } else if flow.kind == .image, let data = flow.pickedImageData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: 220).clipped()
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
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
        if flow.allowance.featureBool("isPlus") { return featureText("Plus · kein Tageslimit für Video-Uploads", "Plus · no daily video upload limit") }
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
                .onChange(of: flow.caption) { value in
                    if flow.kind == .video && value.count > UploadFlowLogic.titleLimit { flow.caption = String(value.prefix(UploadFlowLogic.titleLimit)) }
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
                    // Dezent und ohne Kauf: nur Hinweis, Tippen erklärt Plus (iOS hat keinen Plus-Kauf).
                    if !user.isPlus, !flow.isSponsorUpload, vm.plusMaxVideoSeconds > maxSeconds {
                        Button { showPlusInfo = true } label: {
                            HStack(spacing: RVSpacing.xs) {
                                PlusBadge()
                                Text(featureText("bis \(vm.plusMaxVideoSeconds) s", "up to \(vm.plusMaxVideoSeconds) s"))
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(featureText("Rideverse Plus: Videos bis \(vm.plusMaxVideoSeconds) Sekunden", "Rideverse Plus: videos up to \(vm.plusMaxVideoSeconds) seconds"))
                    }
                }
                Text(featureText("Bis zu 3 Hashtags; Vorschlag: #EScooter  #Xiaomi  #RideVerse", "Up to 3 hashtags; suggested: #EScooter  #Xiaomi  #RideVerse"))
            }
            .font(.footnote).foregroundColor(AppColor.textSecondary)
        }
    }
}
