import SwiftUI
import UIKit

/// V3: Partner-Deals für Fahrerinnen und Fahrer. Ein Abruf beim Öffnen und per Ziehen; der Code erscheint nach „Code holen“.
@MainActor
final class DealsViewModel: ObservableObject {
    @Published private(set) var deals: [SponsorDeal] = []
    @Published private(set) var isPlus = false
    @Published private(set) var isLoading = false
    @Published private(set) var loaded = false
    @Published var errorText: String?
    @Published var revealed: (deal: SponsorDeal, code: String, link: String?)?
    @Published var toast: String?

    private let repository = SponsorDealsRepository()

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await repository.list()
            deals = result.deals
            isPlus = result.isPlus
            loaded = true
            errorText = nil
        } catch {
            errorText = SponsorDealError.text(error)
        }
    }

    func claim(_ deal: SponsorDeal) async {
        do {
            let result = try await repository.claim(deal.id)
            RVHaptic.success()
            if let index = deals.firstIndex(where: { $0.id == deal.id }) { deals[index].claimed = true }
            revealed = (deal, result.code, result.linkUrl)
        } catch {
            toast = SponsorDealError.text(error)
        }
    }
}

struct DealsView: View {
    @StateObject private var vm = DealsViewModel()
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            if !vm.loaded && vm.isLoading {
                ProgressView().tint(AppColor.accent)
            } else if let error = vm.errorText, vm.deals.isEmpty {
                ErrorStateView(message: error) { Task { await vm.load() } }
            } else if vm.deals.isEmpty {
                EmptyStateView(message: featureText("Gerade keine Deals. Schau bald wieder vorbei – Partner legen regelmäßig neue Vorteile an.",
                                                    "No deals right now. Check back soon – partners add new perks regularly."), systemImage: "gift")
            } else {
                ScrollView {
                    LazyVStack(spacing: RVSpacing.m) {
                        Text(featureText("Vorteile unserer Partner für dich: Code holen und beim Partner einlösen.",
                                         "Perks from our partners: get the code and redeem it with the partner."))
                            .font(.footnote).foregroundColor(AppColor.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RVSpacing.xl)
                        ForEach(vm.deals) { deal in
                            DealCard(deal: deal, isPlus: vm.isPlus) { Task { await vm.claim(deal) } }
                                .rvAppear()
                        }
                    }
                    .padding(.vertical, RVSpacing.m)
                }
                .refreshable { await vm.load() }
            }
        }
        .navigationTitle(featureText("Partner-Deals", "Partner deals"))
        .navigationBarTitleDisplayMode(.large)
        .task { await vm.load() }
        .toast($vm.toast, isError: true)
        .sheet(isPresented: Binding(get: { vm.revealed != nil }, set: { if !$0 { vm.revealed = nil } })) {
            if let revealed = vm.revealed {
                DealCodeSheet(deal: revealed.deal, code: revealed.code, link: revealed.link)
                    .presentationDetents([.medium])
            }
        }
    }
}

/// Karte eines Deals: Partner, Titel, Text, Gültigkeit, Restmenge und „Code holen“.
private struct DealCard: View {
    let deal: SponsorDeal
    let isPlus: Bool
    let onClaim: () -> Void

    private var locked: Bool { deal.plusOnly && !isPlus && !deal.claimed }

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            HStack(spacing: RVSpacing.s) {
                RVIconTile(icon: "gift.fill", tint: AppColor.pulse, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(deal.sponsorName).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    Text(featureText("Partner-Deal", "Partner deal")).font(.caption).foregroundColor(AppColor.textSecondary)
                }
                Spacer()
                if deal.plusOnly {
                    Label("Plus", systemImage: "sparkles").font(.caption.weight(.bold)).foregroundColor(AppColor.onBrand)
                        .padding(.horizontal, RVSpacing.s).padding(.vertical, 3)
                        .background(AppColor.pulse, in: Capsule())
                }
            }
            Text(deal.title).font(.title3.weight(.bold)).foregroundColor(AppColor.textPrimary)
            if !deal.description.isEmpty {
                Text(deal.description).font(.subheadline).foregroundColor(AppColor.textSecondary)
            }
            HStack {
                Text(deal.expiresText).font(.caption).foregroundColor(AppColor.textSecondary)
                Spacer()
                if deal.remaining < 50 && !deal.claimed {
                    Text(featureText("Noch \(deal.remaining)", "\(deal.remaining) left")).font(.caption.weight(.semibold)).foregroundColor(AppColor.warning)
                }
            }
            Button(action: onClaim) {
                Text(deal.claimed ? featureText("Code erneut anzeigen", "Show code again")
                     : (locked ? featureText("Noch nicht freigeschaltet", "Not unlocked yet") : featureText("Code holen", "Get code")))
                    .font(.headline)
                    .foregroundColor(deal.claimed ? AppColor.textPrimary : AppColor.onBrand)
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .background(deal.claimed ? AppColor.surfaceRaised : AppColor.pulse, in: Capsule())
            }
            .buttonStyle(RVPressStyle())
            .disabled(locked)
            .opacity(locked ? 0.55 : 1)
        }
        .padding(RVSpacing.l)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        .padding(.horizontal, RVSpacing.l)
    }
}

/// Zeigt den eingelösten Code groß zum Kopieren und optional den Link zum Partner.
struct DealCodeSheet: View {
    let deal: SponsorDeal
    let code: String
    let link: String?
    @State private var copied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: RVSpacing.l) {
            Capsule().fill(AppColor.separator).frame(width: 36, height: 5).padding(.top, RVSpacing.s)
            Text(deal.sponsorName).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            Text(deal.title).font(.title3.weight(.bold)).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.center)
            Button {
                UIPasteboard.general.string = code
                RVHaptic.light()
                withAnimation(RVMotion.settle) { copied = true }
            } label: {
                HStack(spacing: RVSpacing.s) {
                    Text(code).font(.system(.title2, design: .monospaced).weight(.bold)).foregroundColor(AppColor.textPrimary)
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").foregroundColor(AppColor.accent)
                }
                .padding(.horizontal, RVSpacing.xl).padding(.vertical, RVSpacing.m)
                .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous).stroke(AppColor.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            }
            .buttonStyle(RVPressStyle())
            .accessibilityLabel(Text(featureText("Code kopieren", "Copy code")))
            Text(copied ? featureText("Kopiert", "Copied") : featureText("Tippen zum Kopieren", "Tap to copy"))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if let link, let url = URL(string: link) {
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Zum Partner", "Go to partner"))) { openURL(url) }
                    .padding(.horizontal, RVSpacing.xl)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l)
        .frame(maxWidth: .infinity)
        .background(AppColor.background.ignoresSafeArea())
    }
}
