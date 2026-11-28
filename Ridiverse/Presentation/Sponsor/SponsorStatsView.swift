import SwiftUI

/// V3: „Meine Reichweite“ – Sponsoren sehen Aufrufe, Link-Klicks, Likes und Kommentare ihrer Videos.
/// Spiegel zu Android `SponsorStatsSheet`: Summenzeile oben, darunter kompakte Liste mit Trennlinien.
@MainActor
final class SponsorStatsViewModel: ObservableObject {
    @Published private(set) var stats: SponsorStats?
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do { stats = try await SponsorRepository.shared.stats() }
        catch { errorText = featureText("Die Reichweite konnte nicht geladen werden.", "Could not load your reach.") }
    }
}

struct SponsorStatsView: View {
    @StateObject private var vm = SponsorStatsViewModel()

    var body: some View {
        ZStack {
            RVBackdrop()
            content
        }
        .navigationTitle(featureText("Meine Reichweite", "My reach"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
    }

    @ViewBuilder
    private var content: some View {
        if let stats = vm.stats {
            ScrollView {
                LazyVStack(spacing: 0) {
                    HStack {
                        total(stats.views, featureText("Aufrufe", "Views"))
                        Spacer()
                        total(stats.linkClicks, featureText("Link-Klicks", "Link clicks"))
                        Spacer()
                        total(stats.likes, featureText("Likes", "Likes"))
                        Spacer()
                        total(stats.comments, featureText("Kommentare", "Comments"))
                    }
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    Text(featureText("Aufrufe zählen einmal je App-Sitzung, eigene Aufrufe zählen nicht. Die Zahlen werden etwa alle 2 Minuten aktualisiert.",
                                     "Views count once per app session; your own views do not count. Numbers refresh about every 2 minutes."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.bottom, RVSpacing.s)
                    // V3: Partner-Deals – Sponsoren geben der Community echte Vorteile und sehen jede Einlösung.
                    RVGroup {
                        NavigationLink { MyDealsView() } label: {
                            RVListRow(icon: "gift", title: featureText("Deals verwalten", "Manage deals"), subtitle: featureText("Rabattcodes anlegen und Einlösungen sehen", "Create discount codes and see redemptions"), tint: AppColor.pulse)
                        }.buttonStyle(.plain)
                    }
                    .padding(.bottom, RVSpacing.m)
                    RVDivider()
                    if stats.items.isEmpty {
                        EmptyStateView(message: featureText("Noch keine veröffentlichten Sponsor-Videos.", "No published sponsor videos yet."), systemImage: "chart.bar")
                            .padding(.vertical, RVSpacing.xl)
                    }
                    ForEach(stats.items) { item in
                        row(item)
                        RVDivider()
                    }
                }
            }
            .refreshable { await vm.load() }
        } else if let error = vm.errorText {
            ErrorStateView(message: error) { Task { await vm.load() } }
        } else {
            ProgressView().tint(AppColor.accent)
        }
    }

    private func total(_ value: Int64, _ label: String) -> some View {
        VStack(spacing: RVSpacing.xs / 2) {
            Text("\(value)").font(.headline).foregroundColor(AppColor.textPrimary)
            Text(label).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
        }
    }

    private func row(_ item: SponsorStats.Item) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            AsyncImage(url: item.thumbnailUrl.flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: { AppColor.surfaceElevated }
                .frame(width: RVSpacing.xxxl * 2, height: RVSpacing.xxxl * 3)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(item.caption.isEmpty ? featureText("Ohne Beschreibung", "No caption") : item.caption)
                    .font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(2)
                Text("\(item.views) " + featureText("Aufrufe", "views") + " · \(item.linkClicks) " + featureText("Klicks", "clicks"))
                    .font(.caption.weight(.semibold)).foregroundColor(AppColor.accent).lineLimit(1)
                Text("\(item.likeCount) " + featureText("Likes", "likes") + " · \(item.commentCount) " + featureText("Kommentare", "comments"))
                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                if !item.visible {
                    Text(featureText("Ausgeblendet", "Hidden")).font(.caption).foregroundColor(AppColor.error)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
    }
}
