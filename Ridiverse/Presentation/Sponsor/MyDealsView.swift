import SwiftUI

/// V3: Deal-Verwaltung für Sponsoren – eigene Deals mit Code und Einlösungen, neuen Deal anlegen, Deal beenden.
@MainActor
final class MyDealsViewModel: ObservableObject {
    @Published private(set) var deals: [SponsorDeal] = []
    @Published private(set) var canCreate = false
    @Published private(set) var isLoading = false
    @Published var toast: String?
    @Published var errorText: String?

    private let repository = SponsorDealsRepository()

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await repository.mine()
            deals = result.deals
            canCreate = result.canCreate
            errorText = nil
        } catch {
            errorText = SponsorDealError.text(error)
        }
    }

    func create(title: String, description: String, code: String, link: String, days: Int, maxClaims: Int, plusOnly: Bool) async -> Bool {
        do {
            try await repository.create(title: title, description: description, code: code, linkUrl: link.trimmingCharacters(in: .whitespaces), days: days, maxClaims: maxClaims, plusOnly: plusOnly)
            RVHaptic.success()
            await load()
            return true
        } catch {
            toast = SponsorDealError.text(error)
            return false
        }
    }

    func delete(_ deal: SponsorDeal) async {
        do { try await repository.delete(deal.id); deals.removeAll { $0.id == deal.id } }
        catch { toast = SponsorDealError.text(error) }
    }
}

struct MyDealsView: View {
    @StateObject private var vm = MyDealsViewModel()
    @State private var showCreate = false
    @State private var pendingDelete: SponsorDeal?

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    Text(featureText("Gib der Community einen echten Vorteil – zum Beispiel einen Rabattcode. Jede Einlösung siehst du hier.",
                                     "Give the community a real perk – for example a discount code. You see every redemption here."))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RVSpacing.xl).padding(.top, RVSpacing.s)
                    if vm.canCreate {
                        RidiversePrimaryButton(title: LocalizedStringKey(featureText("Neuen Deal anlegen", "Create new deal"))) { showCreate = true }
                            .padding(.horizontal, RVSpacing.l).padding(.top, RVSpacing.m)
                    }
                    if let error = vm.errorText, vm.deals.isEmpty {
                        ErrorStateView(message: error) { Task { await vm.load() } }.frame(height: 240)
                    } else if vm.deals.isEmpty && !vm.isLoading {
                        EmptyStateView(message: featureText("Noch keine Deals.", "No deals yet."), systemImage: "gift").frame(height: 240)
                    } else {
                        RVSectionHeader(title: featureText("Deine Deals", "Your deals"))
                        RVGroup {
                            ForEach(Array(vm.deals.enumerated()), id: \.element.id) { index, deal in
                                if index > 0 { RVDivider(inset: RVSpacing.l) }
                                row(deal)
                            }
                        }
                    }
                }
                .padding(.bottom, RVSpacing.xxl)
            }
            .refreshable { await vm.load() }
        }
        .navigationTitle(featureText("Deals", "Deals"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .toast($vm.toast, isError: true)
        .sheet(isPresented: $showCreate) { CreateDealSheet(vm: vm).presentationDetents([.large]) }
        .confirmationDialog(featureText("Deal beenden?", "End deal?"), isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button(featureText("Beenden und löschen", "End and delete"), role: .destructive) {
                if let deal = pendingDelete { Task { await vm.delete(deal) } }
                pendingDelete = nil
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { pendingDelete = nil }
        }
    }

    private func row(_ deal: SponsorDeal) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(deal.title).font(.body.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text((deal.code ?? "") + " · " + deal.expiresText).font(.caption).foregroundColor(AppColor.textSecondary)
                Text(featureText("\(deal.claimCount) von \(deal.maxClaims) eingelöst", "\(deal.claimCount) of \(deal.maxClaims) redeemed") + (deal.plusOnly ? " · Plus" : ""))
                    .font(.caption.weight(.semibold)).foregroundColor(deal.active ? AppColor.accent : AppColor.textSecondary)
            }
            Spacer()
            Button(role: .destructive) { pendingDelete = deal } label: {
                Image(systemName: "trash").foregroundColor(AppColor.error)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(featureText("Deal beenden", "End deal")))
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
    }
}

/// Formular für einen neuen Deal. Alle Grenzen prüft zusätzlich der Server.
private struct CreateDealSheet: View {
    @ObservedObject var vm: MyDealsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var code = ""
    @State private var link = ""
    @State private var days = 14
    @State private var maxClaims = 100
    @State private var plusOnly = false
    @State private var saving = false

    private var valid: Bool {
        title.trimmingCharacters(in: .whitespaces).count >= 3 && code.trimmingCharacters(in: .whitespaces).count >= 3
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(featureText("Angebot", "Offer")) {
                    TextField(featureText("Titel, z. B. „10 % auf Reifen“", "Title, e.g. “10 % off tyres”"), text: $title)
                    TextField(featureText("Beschreibung (optional)", "Description (optional)"), text: $description, axis: .vertical).lineLimit(2...4)
                }
                Section(featureText("Einlösen", "Redeem")) {
                    TextField(featureText("Code, z. B. RIDE10", "Code, e.g. RIDE10"), text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField(featureText("Link zum Shop (https, optional)", "Shop link (https, optional)"), text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section(featureText("Rahmen", "Limits")) {
                    Stepper(featureText("Laufzeit: \(days) Tage", "Duration: \(days) days"), value: $days, in: 1...90)
                    Stepper(featureText("Kontingent: \(maxClaims)", "Quota: \(maxClaims)"), value: $maxClaims, in: 10...10000, step: 10)
                    Toggle(featureText("Nur für freigeschaltete Konten", "Unlocked accounts only"), isOn: $plusOnly)
                }
            }
            .navigationTitle(featureText("Neuer Deal", "New deal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Anlegen", "Create")) {
                        saving = true
                        Task {
                            let ok = await vm.create(title: title, description: description, code: code.trimmingCharacters(in: .whitespaces), link: link, days: days, maxClaims: maxClaims, plusOnly: plusOnly)
                            saving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(!valid || saving)
                }
            }
        }
    }
}
