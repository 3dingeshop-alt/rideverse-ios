import SwiftUI

/// Pflicht-Kennzeichnung der Partner-Vorteile.
struct AdTag: View {
    var body: some View {
        Text(featureText("Anzeige", "Ad"))
            .font(.caption2.weight(.bold))
            .foregroundColor(AppColor.onBrand)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, RVSpacing.s)
            .padding(.vertical, RVSpacing.xs / 2)
            .background(AppColor.brandGradient, in: Capsule())
    }
}

/// „Vorteile“: kompakte Liste der Rabattcodes geprüfter Partner. Wird in einen vorhandenen NavigationStack geschoben.
struct SponsorDealsView: View {
    let isAdmin: Bool

    @StateObject private var vm = SponsorDealsViewModel()
    @State private var selected: SponsorDeal?
    @State private var deleteTarget: SponsorDeal?

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 0) {
                if vm.isSponsor {
                    NavigationLink { MySponsorDealsView() } label: {
                        RVListRow(icon: "tag", title: featureText("Meine Vorteile", "My deals"),
                                  subtitle: featureText("Anlegen, Einlösungen ansehen, löschen", "Create, see redemptions, delete"))
                    }.buttonStyle(.plain)
                    RVDivider()
                }
                content
            }
        }
        .navigationTitle(featureText("Vorteile", "Deals"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .toast($vm.toast)
        .toast($vm.errorToast, isError: true)
        .sheet(item: $selected) { deal in
            SponsorDealDetailView(deal: deal) { vm.markClaimed(deal.id) }
        }
        .confirmationDialog(
            featureText("Vorteil wirklich löschen?", "Really delete this deal?"),
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { deal in
            Button(featureText("Löschen", "Delete"), role: .destructive) { deleteTarget = nil; Task { await vm.delete(deal) } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { deleteTarget = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !vm.didLoad, let error = vm.errorText {
            ErrorStateView(message: error) { Task { await vm.load() } }
        } else if !vm.didLoad {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if vm.deals.isEmpty {
            EmptyStateView(message: featureText("Gerade gibt es keine Vorteile. Schau bald wieder rein.",
                                                "There are no deals right now. Check back soon."), systemImage: "tag")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    Text(featureText("Rabatte und Gutscheine geprüfter Partner. Das Angebot kommt vom Partner, RideVerse verkauft nichts.",
                                     "Discounts and vouchers from vetted partners. The offer is the partner's; RideVerse sells nothing."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    ForEach(vm.deals) { deal in
                        Button { selected = deal } label: { row(deal) }
                            .buttonStyle(RVPressStyle(scale: 0.98))
                            .contextMenu {
                                if isAdmin {
                                    Button(role: .destructive) { deleteTarget = deal } label: {
                                        Label(featureText("Löschen", "Delete"), systemImage: "trash")
                                    }
                                }
                            }
                        RVDivider(inset: RVSpacing.l)
                    }
                }
                .padding(.bottom, RVSpacing.xxl)
            }
            .refreshable { await vm.load() }
        }
    }

    private func row(_ deal: SponsorDeal) -> some View {
        HStack(spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                HStack(spacing: RVSpacing.s) {
                    AdTag()
                    Text(deal.sponsorName).font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Text(deal.title)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text(SponsorDealText.validity(deal))
                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                if deal.claimed {
                    Text(featureText("Schon eingelöst", "Already redeemed"))
                        .font(.caption.weight(.semibold)).foregroundColor(AppColor.success)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(AppColor.textSecondary.opacity(0.7))
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m)
        .contentShape(Rectangle())
    }
}

enum SponsorDealText {
    static func date(_ deal: SponsorDeal) -> String {
        deal.expiresAt.formatted(date: .numeric, time: .omitted)
    }

    static func validity(_ deal: SponsorDeal) -> String {
        featureText("Gültig bis ", "Valid until ") + date(deal)
            + " · " + featureText("\(deal.remaining) verfügbar", "\(deal.remaining) left")
    }
}
