import Foundation

/// Lokale Merkliste (Favoriten) und Suchverlauf der Sound-Auswahl, je Gerät. Nur Anzeige; keine Server-Daten.
@MainActor final class SoundPickerStore: ObservableObject {
    private let favKey = "rideverse.sounds.favorites"
    private let historyKey = "rideverse.sounds.history"
    @Published private(set) var favorites: Set<String>
    @Published private(set) var history: [String]

    init() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: favKey) ?? [])
        history = UserDefaults.standard.stringArray(forKey: historyKey) ?? []
    }

    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        UserDefaults.standard.set(Array(favorites), forKey: favKey)
    }

    func remember(_ query: String) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return }
        history.removeAll { $0.caseInsensitiveCompare(text) == .orderedSame }
        history.insert(text, at: 0)
        history = Array(history.prefix(20))
        UserDefaults.standard.set(history, forKey: historyKey)
    }

    func forget(_ query: String) {
        history.removeAll { $0 == query }
        UserDefaults.standard.set(history, forKey: historyKey)
    }
}
