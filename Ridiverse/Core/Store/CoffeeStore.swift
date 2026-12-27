import Combine
import Foundation
import StoreKit

/// Kaffee-Käufe über Apple (StoreKit 2). Es gibt nichts freizuschalten: Nach einem von Apple bestätigten Kauf folgt nur das Dankeschön.
/// Der Kauf wird nicht mit dem RideVerse-Konto verknüpft und nicht an unseren Server gemeldet.
@MainActor
final class CoffeeStore: ObservableObject {
    static let shared = CoffeeStore()

    /// Schalter für alle Einstiege. Erst auf `true` stellen, wenn der Apple-Vertrag für bezahlte Apps aktiv ist und die drei
    /// Käufe mit der Version eingereicht werden. Bis dahin sehen nur Admins den Kaffee: Apple lehnt sichtbare Funktionen ab,
    /// die noch nicht gehen (Richtlinie 2.1, auch „bald verfügbar“).
    static let isReleased = false

    static func isVisible(for user: User?) -> Bool { isReleased || user?.role == .admin }

    enum LoadState { case idle, loading, ready, unavailable }

    @Published private(set) var products: [CoffeeSize: StoreKit.Product] = [:]
    @Published private(set) var loadState: LoadState = .idle
    @Published private(set) var buying: CoffeeSize?
    @Published var message: String?
    /// Die Kaffee-Seite ist offen.
    @Published private(set) var isOpen = false
    /// Für diesen Kaffee läuft das Dankeschön bzw. wartet es auf einen passenden Moment (nie während einer Fahrt).
    @Published var thanks: CoffeeSize?

    private var updates: Task<Void, Never>?

    private init() {}

    /// Hört ab App-Start auf Käufe, die später fertig werden (z. B. von den Eltern erlaubt oder nach einem Abbruch der App).
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.complete(result)
            }
        }
    }

    func open() {
        message = nil
        isOpen = true
        Task { await load() }
    }

    func close() { isOpen = false }

    func load() async {
        guard products.count < CoffeeSize.allCases.count, loadState != .loading else { return }
        loadState = .loading
        do {
            let loaded = try await StoreKit.Product.products(for: CoffeeSize.allCases.map(\.productID))
            var found: [CoffeeSize: StoreKit.Product] = [:]
            for product in loaded { if let size = CoffeeSize(productID: product.id) { found[size] = product } }
            products = found
            loadState = found.isEmpty ? .unavailable : .ready
        } catch {
            loadState = .unavailable
        }
    }

    func buy(_ size: CoffeeSize) async {
        guard buying == nil, let product = products[size] else { return }
        guard AppStore.canMakePayments else {
            message = featureText("Käufe sind auf diesem iPhone ausgeschaltet.", "Purchases are turned off on this iPhone.")
            return
        }
        buying = size
        message = nil
        defer { buying = nil }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if await !complete(result) {
                    message = featureText("Apple konnte den Kauf nicht bestätigen.", "Apple could not confirm the purchase.")
                }
            case .pending:
                message = featureText("Der Kauf wartet noch auf eine Freigabe.", "The purchase is waiting for approval.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = featureText("Der Kauf hat nicht geklappt. Bitte versuche es später noch einmal.", "The purchase did not work. Please try again later.")
        }
    }

    /// Schließt einen bestätigten Kauf ab, damit derselbe Kaffee sofort wieder gekauft werden kann.
    @discardableResult
    private func complete(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        guard case .verified(let transaction) = result, let size = CoffeeSize(productID: transaction.productID) else { return false }
        await transaction.finish()
        // Erstattungen kommen auf demselben Weg an – dafür gibt es kein Dankeschön.
        if transaction.revocationDate == nil { thanks = size }
        return true
    }
}
