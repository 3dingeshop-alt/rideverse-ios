import Foundation

/// Zustand der Liste „Vorteile“ (für alle).
@MainActor
final class SponsorDealsViewModel: ObservableObject {
    @Published private(set) var deals: [SponsorDeal] = []
    @Published private(set) var isLoading = false
    @Published private(set) var didLoad = false
    @Published private(set) var errorText: String?
    /// Eigenes Konto ist Partner → Einstieg „Meine Vorteile“.
    @Published private(set) var isSponsor = false
    @Published var toast: String?
    @Published var errorToast: String?

    private let repository = SponsorDealRepository()

    func load() async {
        if let status = try? await SponsorRepository.shared.status() { isSponsor = status.isSponsor }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            deals = try await repository.list()
            errorText = nil
            didLoad = true
        } catch {
            errorText = SponsorErrorText.deal(error)
            if didLoad { errorToast = errorText }
        }
    }

    /// Nur die Markierung; die Liste wird nicht neu geladen, damit ein gerade aufgebrauchter Vorteil stehen bleibt.
    func markClaimed(_ id: String) {
        if let index = deals.firstIndex(where: { $0.id == id }) { deals[index].claimed = true }
    }

    /// Nur Admin (der Server prüft die Rechte).
    func delete(_ deal: SponsorDeal) async {
        do {
            try await repository.delete(dealId: deal.id)
            deals.removeAll { $0.id == deal.id }
            toast = featureText("Vorteil gelöscht.", "Deal deleted.")
        } catch {
            errorToast = SponsorErrorText.deal(error)
        }
    }
}

/// Zustand der Partner-Ansicht „Meine Vorteile“.
@MainActor
final class MySponsorDealsViewModel: ObservableObject {
    @Published private(set) var deals: [SponsorDeal] = []
    @Published private(set) var canCreate = false
    @Published private(set) var maxActive = 5
    @Published private(set) var isLoading = false
    @Published private(set) var didLoad = false
    @Published private(set) var errorText: String?
    @Published var toast: String?
    @Published var errorToast: String?

    private let repository = SponsorDealRepository()

    var activeCount: Int { deals.filter(\.active).count }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let mine = try await repository.mine()
            deals = mine.deals
            canCreate = mine.canCreate
            maxActive = mine.maxActive
            errorText = nil
            didLoad = true
        } catch {
            errorText = SponsorErrorText.deal(error)
            if didLoad { errorToast = errorText }
        }
    }

    func delete(_ deal: SponsorDeal) async {
        do {
            try await repository.delete(dealId: deal.id)
            deals.removeAll { $0.id == deal.id }
            toast = featureText("Vorteil gelöscht.", "Deal deleted.")
        } catch {
            errorToast = SponsorErrorText.deal(error)
        }
    }
}
