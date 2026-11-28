import Foundation

/// Zustand des Sponsoren-Showcase. Lädt beim Öffnen die erste Seite und danach nur auf Nachfrage (Cursor), kein Dauerabruf.
/// Der Server hält die Liste 5 Minuten im Zwischenspeicher (Vertrag §2.4).
@MainActor
final class ShowcaseViewModel: ObservableObject {
    @Published private(set) var items: [ShowcaseItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorText: String?
    @Published private(set) var hasMore = false
    @Published var toast: String?
    /// V3: eigenes Konto ist Sponsor → Einstieg „Meine Reichweite“.
    @Published private(set) var isSponsor = false

    private var cursor: String?
    private var didLoad = false
    private let repository = SponsorRepository.shared

    func loadIfNeeded() async {
        if let status = try? await repository.status() { isSponsor = status.isSponsor }
        guard !didLoad else { return }
        await reload()
    }

    func reload() async {
        guard !isLoading else { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let page = try await repository.listShowcase(cursor: nil)
            items = page.items
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            didLoad = true
        } catch {
            errorText = SponsorErrorText.showcase(error)
        }
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore, !isLoading, let cursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await repository.listShowcase(cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            self.cursor = page.nextCursor
            hasMore = page.nextCursor != nil
        } catch {
            toast = SponsorErrorText.showcase(error)
        }
    }

    /// Sponsor oder Admin löscht ein Video; das Monatskontingent kommt dadurch nicht zurück.
    func delete(_ item: ShowcaseItem) async {
        do {
            try await repository.deleteSponsorVideo(shortId: item.id)
            items.removeAll { $0.id == item.id }
            toast = featureText("Video gelöscht.", "Video deleted.")
        } catch {
            toast = featureText("Löschen fehlgeschlagen.", "Could not delete the video.")
        }
    }
}
