import Foundation

/// Auslöser für „Beitrag erstellen“ vom Mittel-„+“ der Tab-Leiste (wie bei TikTok). Die Leiste setzt die Anfrage und
/// wechselt zum Feed; der Feed öffnet den Erstellen-Dialog und verbraucht die Anfrage. Spiegel zu Android `CreateRequest`.
final class CreateRequest: ObservableObject {
    static let shared = CreateRequest()
    @Published var pending = false
}
