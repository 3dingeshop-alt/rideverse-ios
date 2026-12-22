import SwiftUI

/// Videos zu einem Treffen: freigegebene ansehen, eigene einreichen. Freigeben dürfen nur Zweitaktkalender und Admin.
struct ZweitaktVideoSection: View {
    let eventId: String
    @State private var videos: [EventVideo] = []
    @State private var submitting = false

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("Videos vom Treffen", "Videos from this event"))
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            if videos.isEmpty {
                Text(featureText("Noch keine Videos.", "No videos yet.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RVSpacing.s) {
                        ForEach(videos) { video in
                            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                                EventVideoThumbnail(video: video)
                                Text(video.status == "PENDING" ? featureText("Wird geprüft", "In review")
                                     : video.status == "REJECTED" ? featureText("Nicht freigegeben", "Not approved") : "@" + video.username)
                                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                            }
                            .frame(width: 108)
                        }
                    }
                }
            }
            Button { submitting = true } label: {
                Label(featureText("Video hochladen", "Upload a video"), systemImage: "video.badge.plus")
                    .font(.headline).foregroundColor(AppColor.accent)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(AppColor.accentSoft, in: Capsule())
            }
        }
        .task { await load() }
        .sheet(isPresented: $submitting, onDismiss: { Task { await load() } }) {
            NavigationStack { EventVideoSubmitView(eventId: eventId) }
        }
    }

    private func load() async {
        if let result = try? await EventVideoRepository().videos(eventId: eventId) { videos = result.videos }
    }
}

/// Vorschaubild; Tippen öffnet das Video im gewohnten Player.
struct EventVideoThumbnail: View {
    let video: EventVideo

    var body: some View {
        NavigationLink {
            ContentDestinationView(item: .video(ShortVideo(id: video.videoId, data: ["authorUid": video.uploaderUid])))
        } label: {
            ZStack {
                AppColor.surfaceElevated
                if let url = video.thumbnailUrl.flatMap(URL.init(string:)) {
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                    }
                }
                Image(systemName: "play.fill").foregroundColor(.white).shadow(radius: 4)
            }
            .frame(width: 108, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(featureText("Video öffnen", "Open video"))
    }
}

/// Eigene Videos auswählen oder ein neues aufnehmen bzw. hochladen.
struct EventVideoSubmitView: View {
    let eventId: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var feed = FeedViewModel()
    @State private var videos: [ShortVideo] = []
    @State private var loading = true
    @State private var creating = false
    @State private var busy = false
    @State private var message: String?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: RVSpacing.s), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                Text(featureText("Tippe auf eines deiner Videos, um es einzureichen. Nach der Freigabe darf der Zweitaktkalender darauf verlinken.",
                                 "Tap one of your videos to submit it. Once approved, Zweitaktkalender may link to it."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                Button { creating = true } label: {
                    Label(featureText("Neues Video hochladen", "Upload a new video"), systemImage: "plus")
                        .font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(AppColor.pulse, in: Capsule())
                }
                if let message { Text(message).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent) }
                if loading { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
                else if videos.isEmpty {
                    Text(featureText("Du hast noch kein fertiges Video.", "You have no finished video yet."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary)
                }
                LazyVGrid(columns: columns, spacing: RVSpacing.s) {
                    ForEach(videos) { video in tile(video) }
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Video einreichen", "Submit video"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Schließen", "Close")) { dismiss() } } }
        .task { await load() }
        .fullScreenCover(isPresented: $creating, onDismiss: { Task { await load() } }) {
            if let user = auth.currentUser { CreateFlowView(vm: feed, user: user) }
        }
    }

    private func tile(_ video: ShortVideo) -> some View {
        Button { Task { await submit(video) } } label: {
            ZStack(alignment: .bottomLeading) {
                AppColor.surfaceElevated
                if let url = video.thumbnailUrl.flatMap(URL.init(string:)) {
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                    }
                }
                Text(video.caption).font(.caption2).foregroundColor(.white).lineLimit(2).shadow(radius: 3).padding(RVSpacing.xs)
            }
            .frame(height: 160)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            .contentShape(Rectangle())
        }
        .disabled(busy)
    }

    private func load() async {
        guard let uid = auth.currentUser?.uid else { loading = false; return }
        let all = (try? await FeedRepository().getShortsByAuthor(uid: uid)) ?? []
        videos = all.filter { !$0.isHiddenByModerator }.sorted { $0.createdAtEpochMillis > $1.createdAtEpochMillis }
        loading = false
    }

    private func submit(_ video: ShortVideo) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            try await EventVideoRepository().submit(videoId: video.id, eventId: eventId)
            message = featureText("Eingereicht. Der Zweitaktkalender prüft das Video.", "Submitted. Zweitaktkalender will review it.")
        } catch { message = error.clubMessage }
    }
}

/// Prüfkarte oben im Zweitakt-Tab: erscheint nur, wenn der Server den Abruf erlaubt (Zweitaktkalender und Admin).
struct ZweitaktReviewCard: View {
    @State private var pending: [EventVideo]?

    var body: some View {
        Group {
            if let pending {
                NavigationLink { EventVideoReviewView() } label: {
                    HStack(spacing: RVSpacing.m) {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(AppColor.accent)
                        Text(featureText("Videos prüfen", "Review videos")).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary)
                        Spacer(minLength: 0)
                        Text("\(pending.count)").font(.subheadline.weight(.heavy)).foregroundColor(AppColor.accent)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
                    }
                    .padding(RVSpacing.l)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                }
                .buttonStyle(RVPressStyle(scale: 0.98))
            }
        }
        .task { pending = try? await EventVideoRepository().pending() }
    }
}

struct EventVideoReviewView: View {
    @State private var videos: [EventVideo] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if loading { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
                else if videos.isEmpty {
                    Text(featureText("Nichts zu prüfen.", "Nothing to review.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                }
                ForEach(videos) { video in row(video) }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Videos prüfen", "Review videos"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ video: EventVideo) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            EventVideoThumbnail(video: video)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(video.eventName).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
                Text([video.eventDate, "@" + video.username].joined(separator: " · ")).font(.caption).foregroundColor(AppColor.textSecondary)
                Text(video.caption).font(.footnote).foregroundColor(AppColor.textPrimary).lineLimit(3)
                HStack(spacing: RVSpacing.l) {
                    Button(featureText("Freigeben", "Approve")) { Task { await decide(video, true) } }
                        .font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                    Button(featureText("Ablehnen", "Reject")) { Task { await decide(video, false) } }
                        .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error)
                }
                .padding(.top, RVSpacing.xs)
            }
            Spacer(minLength: 0)
        }
        .padding(RVSpacing.m)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func load() async {
        do { videos = try await EventVideoRepository().pending() } catch { self.error = error.clubMessage }
        loading = false
    }

    private func decide(_ video: EventVideo, _ approve: Bool) async {
        do {
            try await EventVideoRepository().review(videoId: video.videoId, approve: approve)
            videos.removeAll { $0.id == video.id }
        } catch { self.error = error.clubMessage }
    }
}
