import Foundation

/// Die drei Kaffees zum Unterstützen: einmalige, beliebig oft wiederholbare Käufe (Verbrauchsartikel), kein Abo, keine Gegenleistung.
/// Der angezeigte Preis kommt immer von Apple; `plannedPrice` ist der Betrag, der in App Store Connect einzutragen ist.
enum CoffeeSize: Int, CaseIterable, Identifiable {
    case small = 1
    case medium = 2
    case large = 3

    var id: Int { rawValue }

    /// Kennung in App Store Connect. Nach dem Anlegen nie mehr ändern.
    var productID: String {
        switch self {
        case .small: return "com.scootverse.app.coffee.small"
        case .medium: return "com.scootverse.app.coffee.medium"
        case .large: return "com.scootverse.app.coffee.large"
        }
    }

    var plannedPrice: String {
        switch self {
        case .small: return "2 €"
        case .medium: return "5 €"
        case .large: return "10 €"
        }
    }

    init?(productID: String) {
        guard let match = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = match
    }

    /// So viele Mopeds fahren in der Danke-Animation vorbei.
    var riders: Int { rawValue }
}
