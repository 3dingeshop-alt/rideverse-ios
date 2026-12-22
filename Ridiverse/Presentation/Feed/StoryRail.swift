import SwiftUI
import FirebaseAuth

/// Story-Reihe im Postfach als hochkante Karten: zuerst „Deine Story“, danach eine Karte je Person (24 Stunden).
/// Neue Storys haben einen farbigen Rand und stehen vorn, schon gesehene rücken nach hinten.
struct InboxStoryRow: View {
    @StateObject private var store = StoryStore()
    @StateObject private var feed = FeedViewModel()
    @ObservedObject private var seen = StorySeenStore.shared
    @ObservedObject private var uploads = StoryUploads.shared
    @EnvironmentObject private var auth: AuthViewModel
    @State private var creating = false
    @State private var choosing = false
    @State private var creatingVideo = false
    private let cardWidth = RVSpacing.xxxl * 3
    private let cardHeight = RVSpacing.xxxl * 5
    private var uid: String { Auth.auth().currentUser?.uid ?? "" }
    private var uploadError: String? {
        if case .failed(let message) = uploads.state { return message }
        return nil
    }

    var body: some View {
        let groups = store.groups(ownUid: uid) { seen.isSeen($0) }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                createCard
                if groups.isEmpty && store.isLoading {
                    ForEach(0..<3, id: \.self) { _ in placeholder }
                } else {
                    ForEach(groups) { group in
                        Button { store.open(group, in: groups) { seen.isSeen($0) } } label: { personCard(group) }
                            .buttonStyle(RVPressStyle(scale: 0.95))
                            .accessibilityLabel(Text(group.name))
                            .accessibilityValue(group.unseen ? featureText("Neue Story", "New story") : featureText("Angesehen", "Seen"))
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
            }
            .padding(.horizontal, RVSpacing.l)
            .padding(.vertical, RVSpacing.xs)
            .animation(RVMotion.settle, value: groups)
        }
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { StorySeenStore.shared.rowFrame = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { StorySeenStore.shared.rowFrame = $0 }
        })
        .task(id: uid) {
            store.reset()
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { break }
            }
        }
        .onChange(of: uploads.finished) { _ in Task { await store.refresh() } }
        .fullScreenCover(isPresented: $creating, onDismiss: { Task { await store.refresh() } }) {
            if let user = auth.currentUser { CreateFlowView(vm: feed, user: user) }
        }
        // Ein einziger Betrachter für alle Storys: beim Weiterblättern wird er nicht neu eingeblendet.
        .fullScreenCover(isPresented: Binding(get: { store.selected != nil }, set: { if !$0 { store.selected = nil } })) {
            StoryPlayerCover(uid: uid, store: store)
        }
        .toast($store.error, isError: true)
    }

    // MARK: - Karten

    private var createCard: some View {
        Button { choosing = true } label: {
            card {
                AppColor.surfaceElevated
            } footer: {
                VStack(spacing: RVSpacing.s) {
                    if uploads.isBusy {
                        ProgressView().tint(AppColor.accent)
                    } else {
                        Image(systemName: uploadError == nil ? "plus.circle.fill" : "exclamationmark.arrow.circlepath")
                            .font(.title).foregroundColor(uploadError == nil ? AppColor.accent : AppColor.error)
                    }
                    Text(createTitle).font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.center)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).strokeBorder(AppColor.glassBorder, lineWidth: 1))
            .animation(RVMotion.fade, value: uploads.state)
        }
        .buttonStyle(RVPressStyle(scale: 0.95))
        .disabled(uploads.isBusy)
        .confirmationDialog(featureText("Deine Story", "Your story"), isPresented: $choosing, titleVisibility: .visible) {
            if uploadError != nil {
                Button(featureText("Erneut hochladen", "Try again")) { uploads.retry() }
                Button(featureText("Video verwerfen", "Discard video"), role: .destructive) { uploads.discard() }
            } else {
                Button(featureText("Kamera oder Foto", "Camera or photo")) { creating = true }
                Button(featureText("Video (max. 15 Sek.)", "Video (max. 15 sec)")) { creatingVideo = true }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            if let uploadError { Text(uploadError) }
        }
        .sheet(isPresented: $creatingVideo) { StoryVideoSheet {} }
    }

    private var createTitle: String {
        if uploads.isBusy { return featureText("Wird hochgeladen …", "Uploading …") }
        return uploadError == nil ? featureText("Deine Story", "Your story") : featureText("Nicht hochgeladen", "Not uploaded")
    }

    private func personCard(_ group: StoryGroup) -> some View {
        card {
            ZStack {
                CachedAsyncImage(url: URL(string: group.cover)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { AppColor.surfaceElevated }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                if group.hasVideo { Image(systemName: "play.fill").font(.title3).foregroundColor(AppColor.onMedia).shadow(radius: 3) }
            }
        } footer: {
            VStack(spacing: RVSpacing.xs) {
                AuthorAvatar(avatarUrl: group.avatar, username: group.name, size: 32, uid: group.uid)
                Text(group.uid == uid ? featureText("Du", "You") : group.name)
                    .font(.caption2.weight(.semibold)).foregroundColor(AppColor.onMedia).lineLimit(1)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous)
                .strokeBorder(group.unseen ? AnyShapeStyle(AppColor.brandGradient) : AnyShapeStyle(AppColor.separator), lineWidth: group.unseen ? 3 : 1)
        )
    }

    private var placeholder: some View {
        card { AppColor.surfaceRaised } footer: { Circle().fill(AppColor.surfaceElevated).frame(width: 32, height: 32) }
            .opacity(0.6)
            .accessibilityHidden(true)
    }

    /// Die leere Fläche bestimmt die Größe; das Bild liegt nur darauf und kann die Karte nicht verbreitern.
    private func card<Background: View, Footer: View>(@ViewBuilder _ background: () -> Background, @ViewBuilder footer: () -> Footer) -> some View {
        Color.clear
            .frame(width: cardWidth, height: cardHeight)
            .overlay { background() }
            .overlay(alignment: .bottom) { footer().padding(RVSpacing.s) }
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contentShape(Rectangle())
    }
}
