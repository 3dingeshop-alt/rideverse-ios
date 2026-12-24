import SwiftUI

/// Partner-Ansicht „Meine Vorteile“: anlegen, Einlösungen sehen, löschen. Ohne Preise und ohne Kauf.
struct MySponsorDealsView: View {
    @StateObject private var vm = MySponsorDealsViewModel()
    @State private var showCreate = false
    @State private var deleteTarget: SponsorDeal?

    var body: some View {
        ZStack {
            RVBackdrop()
            content
        }
        .navigationTitle(featureText("Meine Vorteile", "My deals"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if vm.canCreate && vm.activeCount < vm.maxActive {
                    Button { showCreate = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(featureText("Vorteil anlegen", "Create deal"))
                }
            }
        }
        .task { await vm.load() }
        .toast($vm.toast)
        .toast($vm.errorToast, isError: true)
        .sheet(isPresented: $showCreate) {
            SponsorDealCreateView {
                vm.toast = featureText("Vorteil angelegt. Er erscheint spätestens nach 5 Minuten bei allen.",
                                       "Deal created. Everyone sees it within 5 minutes.")
                Task { await vm.load() }
            }
        }
        .confirmationDialog(
            featureText("Vorteil wirklich löschen?", "Really delete this deal?"),
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { deal in
            Button(featureText("Löschen", "Delete"), role: .destructive) { deleteTarget = nil; Task { await vm.delete(deal) } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { deleteTarget = nil }
        } message: { _ in
            Text(featureText("Der Code ist danach in der App nicht mehr abrufbar.", "The code can no longer be retrieved in the app."))
        }
    }

    @ViewBuilder
    private var content: some View {
        if !vm.didLoad, let error = vm.errorText {
            ErrorStateView(message: error) { Task { await vm.load() } }
        } else if !vm.didLoad {
            ProgressView().tint(AppColor.accent)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    Text(vm.canCreate
                         ? featureText("Aktive Vorteile: ", "Active deals: ") + "\(vm.activeCount) / \(vm.maxActive)"
                         : featureText("Dein Partner-Konto ist nicht freigeschaltet. Deine Vorteile sind für andere ausgeblendet.",
                                       "Your partner account is not approved. Your deals are hidden from others."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                    RVDivider(inset: 0)
                    if vm.deals.isEmpty {
                        EmptyStateView(message: featureText("Du hast noch keinen Vorteil angelegt.", "You have not created a deal yet."), systemImage: "tag")
                            .padding(.vertical, RVSpacing.xl)
                    }
                    ForEach(vm.deals) { deal in
                        row(deal)
                        RVDivider(inset: RVSpacing.l)
                    }
                }
                .padding(.bottom, RVSpacing.xxl)
            }
            .refreshable { await vm.load() }
        }
    }

    private func row(_ deal: SponsorDeal) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(deal.title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
                Text(featureText("Code: ", "Code: ") + (deal.code ?? ""))
                    .font(.caption).foregroundColor(AppColor.textSecondary).textSelection(.enabled)
                Text(featureText("Eingelöst: ", "Redeemed: ") + "\(deal.claimCount) / \(deal.maxClaims)")
                    .font(.caption.weight(.semibold)).foregroundColor(AppColor.accent)
                Text(status(deal)).font(.caption).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            Button(role: .destructive) { deleteTarget = deal } label: {
                Image(systemName: "trash").foregroundColor(AppColor.error)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(featureText("Löschen", "Delete"))
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m)
    }

    private func status(_ deal: SponsorDeal) -> String {
        if deal.active { return featureText("Läuft bis ", "Runs until ") + SponsorDealText.date(deal) }
        if deal.remaining == 0 { return featureText("Vergriffen", "All redeemed") }
        return featureText("Abgelaufen am ", "Expired on ") + SponsorDealText.date(deal)
    }
}
