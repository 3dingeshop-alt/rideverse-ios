import SwiftUI

/// „Top der Woche“: Treppchen für die ersten drei, darunter Platz 4 bis 10 und der eigene Stand.
struct WeeklyTopView: View {
    let user: User
    let vm: FeedViewModel
    let onOpen: (ShortVideo) -> Void
    let onCreate: () -> Void

    @StateObject private var store = WeeklyTopStore()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false
    @State private var videoFor: WeeklyTopStore.Own?

    init(user: User, vm: FeedViewModel, onOpen: @escaping (ShortVideo) -> Void, onCreate: @escaping () -> Void) {
        self.user = user
        self.vm = vm
        self.onOpen = onOpen
        self.onCreate = onCreate
    }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                VStack(spacing: RVSpacing.xs) {
                    Text(featureText("Top der Woche", "Top of the week")).font(RVType.display).foregroundColor(AppColor.textPrimary)
                    Text(subtitle)
                        .font(.footnote).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                }
                .padding(.top, RVSpacing.xxl)
                if store.entries.isEmpty {
                    placeholder.frame(minHeight: 280)
                } else {
                    podium
                    if store.entries.count > 3 {
                        VStack(spacing: 0) {
                            ForEach(Array(store.entries.dropFirst(3))) { entry in
                                row(entry)
                                if entry.id != store.entries.last?.id { RVDivider(inset: 56) }
                            }
                        }
                        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                    }
                }
                ownCard
            }
            .padding(.horizontal, RVSpacing.l)
            .padding(.bottom, RVSpacing.xxl)
        }
        .background(RVBackdrop())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .rideverseAppearance()
        .task { await load() }
        .sheet(isPresented: Binding(get: { videoFor != nil }, set: { if !$0 { videoFor = nil } })) {
            if let own = videoFor { WeeklyTopVideoView(user: user, rank: own.rank, video: own.video) }
        }
        .onAppear {
            let rise: Animation? = reduceMotion ? nil : Animation.spring(response: 0.6, dampingFraction: 0.72).delay(0.1)
            withAnimation(rise) { risen = true }
        }
    }

    private var subtitle: String {
        let base = featureText("Die meisten Likes der letzten 7 Tage", "Most likes in the last 7 days")
        if let category = vm.selectedCategory { return base + " · " + category.localizedLabel }
        return user.vehicleCategories.isEmpty ? base : base + featureText(" in deinen Fahrzeugarten", " for your vehicle types")
    }

    private func load() async { await store.load(uid: user.uid, comparesDays: vm.selectedCategory == nil) { vm.isVisible(.video($0)) } }

    @ViewBuilder private var placeholder: some View {
        if store.isLoading {
            ProgressView().tint(AppColor.accent)
        } else if store.failed {
            ErrorStateView(message: featureText("Die Liste konnte nicht geladen werden.", "Could not load the list.")) { Task { await load() } }
        } else {
            EmptyStateView(message: featureText("Diese Woche hat noch kein Video Likes. Platz 1 ist frei!", "No video has likes this week yet. First place is open!"), systemImage: "trophy")
        }
    }

    // MARK: - Treppchen

    private var podium: some View {
        HStack(alignment: .bottom, spacing: RVSpacing.s) {
            step(1, height: 58)
            step(0, height: 84)
            step(2, height: 40)
        }
    }

    @ViewBuilder private func step(_ index: Int, height: CGFloat) -> some View {
        if store.entries.indices.contains(index) {
            let entry = store.entries[index]
            Button { open(entry) } label: {
                VStack(spacing: RVSpacing.s) {
                    thumbnail(entry.video)
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(medal(entry.rank), lineWidth: entry.rank == 1 ? 3 : 1.5))
                        .overlay(alignment: .top) {
                            if entry.rank == 1 { Image(systemName: "crown.fill").font(.title2).foregroundColor(AppColor.gold).shadow(radius: 4).offset(y: -RVSpacing.l) }
                        }
                    Text(entry.video.authorUsername).font(.caption.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    VStack(spacing: 2) {
                        Text("\(entry.rank)").font(RVType.number).foregroundColor(medal(entry.rank))
                        likes(entry.video)
                    }
                    .frame(maxWidth: .infinity).frame(height: risen ? height : 0, alignment: .center)
                    .clipped()
                    .background(medal(entry.rank).opacity(0.16), in: RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                }
            }
            .buttonStyle(RVPressStyle())
            .accessibilityElement(children: .combine)
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: 1)
        }
    }

    private func medal(_ rank: Int) -> Color {
        switch rank {
        case 1: return AppColor.gold
        case 2: return AppColor.textSecondary
        default: return AppColor.orange
        }
    }

    // MARK: - Zeilen

    private func row(_ entry: WeeklyTopEntry) -> some View {
        Button { open(entry) } label: {
            HStack(spacing: RVSpacing.m) {
                VStack(spacing: 0) {
                    Text("\(entry.rank)").font(RVType.number).foregroundColor(AppColor.textPrimary)
                    changeLabel(entry.change)
                }
                .frame(width: 34)
                thumbnail(entry.video).frame(width: 42, height: 56).clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.video.caption).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    Text(entry.video.authorUsername).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: RVSpacing.s)
                likes(entry.video)
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(RVPressStyle())
    }

    @ViewBuilder private func changeLabel(_ change: RankChange) -> some View {
        Group {
            switch change {
            case .unknown, .same: EmptyView()
            case .new: Text(featureText("NEU", "NEW")).foregroundColor(AppColor.accent)
            case .up(let places): Text("▲ \(places)").foregroundColor(AppColor.success)
            case .down(let places): Text("▼ \(places)").foregroundColor(AppColor.signal)
            }
        }
        .font(.caption2.weight(.bold))
    }

    private func likes(_ video: ShortVideo) -> some View {
        HStack(spacing: RVSpacing.xs) {
            Image(systemName: "heart.fill").foregroundColor(AppColor.heart)
            Text(video.likeCount.compactCount).foregroundColor(AppColor.textPrimary).monospacedDigit()
        }
        .font(.caption.weight(.semibold))
    }

    /// Die leere Fläche bestimmt die Größe; das Bild liegt nur darauf.
    private func thumbnail(_ video: ShortVideo) -> some View {
        Color.clear
            .overlay {
                CachedAsyncImage(url: video.thumbnailUrl.flatMap { URL(string: $0) }, maxPixels: 720) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { RVImagePlaceholder(icon: "video.fill") }
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }

    // MARK: - Eigener Stand

    private var isOfficial: Bool { user.role == .admin || user.username.lowercased() == WeeklyTop.officialUsername }

    private var ownText: String {
        if isOfficial { return featureText("Das offizielle RideVerse-Konto nimmt nicht teil.", "The official RideVerse account does not take part.") }
        guard let own = store.own else {
            return featureText("Du bist diese Woche noch nicht dabei. Ein Video mit dem ersten Like reicht.", "You are not in this week's list yet. One video with its first like is enough.")
        }
        if own.rank == 1 { return featureText("Du führst diese Woche!", "You are leading this week!") }
        let place = featureText("Dein bestes Video steht auf Platz \(own.rank).", "Your best video is at number \(own.rank).")
        guard let missing = own.likesToClimb else { return place }
        return place + " " + (missing == 1 ? featureText("Noch 1 Like bis zum nächsten Platz.", "1 more like to climb a place.")
                                           : featureText("Noch \(missing) Likes bis zum nächsten Platz.", "\(missing) more likes to climb a place."))
    }

    private var ownCard: some View {
        VStack(spacing: RVSpacing.m) {
            if !store.isLoading || !store.entries.isEmpty {
                Text(ownText).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.center)
            }
            if let own = store.own, own.rank <= WeeklyTop.places {
                Button { videoFor = own; RVHaptic.light() } label: {
                    Label(featureText("Video erstellen (für TikTok)", "Create video (for TikTok)"), systemImage: "sparkles")
                        .font(.headline).foregroundColor(AppColor.onGold)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(AppColor.gold, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                }
                .buttonStyle(RVPressStyle())
            }
            Button { dismiss(); onCreate() } label: {
                Label(featureText("Video hochladen", "Upload a video"), systemImage: "plus")
                    .font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
            .buttonStyle(RVPressStyle())
        }
        .rvCard()
    }

    private func open(_ entry: WeeklyTopEntry) {
        Task { @MainActor in
            // Inzwischen entfernt: Liste neu laden statt ein fehlendes Video zu öffnen.
            guard let video = await store.current(entry.video) else {
                await load()
                return
            }
            dismiss()
            onOpen(video)
        }
    }
}
