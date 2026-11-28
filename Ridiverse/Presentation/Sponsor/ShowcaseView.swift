import SwiftUI

/// Sponsoren-Showcase: kompakte Liste freigegebener Werbevideos, jede Zeile klar als „Gesponsert“ gekennzeichnet.
/// Tippen öffnet das Video im normalen Player des Feeds (`onOpen`). Anzeige ohne eigene Datenzugriffe (alles über `ShowcaseViewModel`).
struct ShowcaseView: View {
    let currentUid: String
    let isAdmin: Bool
    let onOpen: (ShowcaseItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = ShowcaseViewModel()
    @State private var deleteTarget: ShowcaseItem?

    var body: some View {
        NavigationStack {
            ZStack {
                RVBackdrop()
                content
            }
            .navigationTitle(featureText("Showcase", "Showcase"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(featureText("Schließen", "Close")) { dismiss() }
                }
            }
        }
        .rideverseAppearance()
        .task { await vm.loadIfNeeded() }
        .toast($vm.toast)
        .confirmationDialog(
            featureText("Video wirklich löschen?", "Really delete this video?"),
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { item in
            Button(featureText("Löschen", "Delete"), role: .destructive) { deleteTarget = nil; Task { await vm.delete(item) } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { deleteTarget = nil }
        } message: { _ in
            Text(featureText("Das Monatskontingent wird dadurch nicht zurückgegeben.", "This does not give back your monthly quota."))
        }
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.items.isEmpty {
            ProgressView().tint(AppColor.accent)
        } else if let error = vm.errorText, vm.items.isEmpty {
            ErrorStateView(message: error) { Task { await vm.reload() } }
        } else if vm.items.isEmpty {
            EmptyStateView(message: featureText("Noch keine Sponsoren-Videos.", "No sponsored videos yet."), systemImage: "megaphone")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    // V3: Partner-Deals stehen ganz oben – der direkte Vorteil für Fahrerinnen und Fahrer.
                    NavigationLink { DealsView() } label: {
                        RVListRow(icon: "gift", title: featureText("Partner-Deals", "Partner deals"), subtitle: featureText("Rabattcodes und Vorteile unserer Partner", "Discount codes and perks from our partners"), tint: AppColor.pulse)
                    }.buttonStyle(.plain)
                    RVDivider()
                    if vm.isSponsor {
                        NavigationLink { SponsorStatsView() } label: {
                            RVListRow(icon: "chart.bar", title: featureText("Meine Reichweite", "My reach"), subtitle: featureText("Aufrufe, Link-Klicks, Likes und Kommentare deiner Videos", "Views, link clicks, likes and comments of your videos"))
                        }.buttonStyle(.plain)
                        RVDivider()
                    }
                    Text(featureText("Werbevideos geprüfter Partner. Sie sind immer als „Gesponsert“ gekennzeichnet.",
                                     "Ads from vetted partners. They are always labelled “Sponsored”."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    ForEach(vm.items) { item in
                        Button { onOpen(item); dismiss() } label: { row(item) }
                            .buttonStyle(RVPressStyle(scale: 0.98))
                            .contextMenu {
                                if item.authorUid == currentUid || isAdmin {
                                    Button(role: .destructive) { deleteTarget = item } label: {
                                        Label(featureText("Löschen", "Delete"), systemImage: "trash")
                                    }
                                }
                            }
                            .onAppear { if item.id == vm.items.last?.id { Task { await vm.loadMore() } } }
                        RVDivider(inset: RVSpacing.l + 56 + RVSpacing.m)
                    }
                    if vm.isLoadingMore { ProgressView().tint(AppColor.accent).padding(RVSpacing.l) }
                }
                .padding(.bottom, RVSpacing.xxl)
            }
            .refreshable { await vm.reload() }
        }
    }

    private func row(_ item: ShowcaseItem) -> some View {
        HStack(spacing: RVSpacing.m) {
            thumbnail(item)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                HStack(spacing: RVSpacing.s) {
                    SponsoredTag()
                    Text(item.sponsorName).font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Text(item.caption.isEmpty ? featureText("Ohne Titel", "Untitled") : item.caption)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: RVSpacing.m) {
                    Label("\(item.likeCount)", systemImage: "heart")
                    Label("\(item.commentCount)", systemImage: "bubble.right")
                    if item.durationSeconds > 0 { Text("\(item.durationSeconds) s") }
                }
                .font(.caption).foregroundColor(AppColor.textSecondary).labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.7))
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m)
        .contentShape(Rectangle())
    }

    private func thumbnail(_ item: ShowcaseItem) -> some View {
        Group {
            if let raw = item.thumbnailUrl, let url = URL(string: raw) {
                CachedAsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
                }
            } else {
                AppColor.surfaceElevated.overlay(Image(systemName: "play.fill").foregroundColor(AppColor.textSecondary))
            }
        }
        .frame(width: 56, height: 80)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
        .accessibilityHidden(true)
    }
}
