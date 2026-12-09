import Foundation

/// Auslöser für „Beitrag erstellen“ vom Mittel-„+“ der Tab-Leiste (wie bei TikTok). Die Leiste setzt die Anfrage und
/// wechselt zum Feed; der Feed öffnet den Erstellen-Dialog und verbraucht die Anfrage. Spiegel zu Android `CreateRequest`.
final class CreateRequest: ObservableObject {
    static let shared = CreateRequest()
    @Published var pending = false
    /// „Diesen Sound verwenden“ (#73): wird vor `pending = true` gesetzt, damit der Feed den Erstellen-Dialog
    /// direkt mit vorbereitetem Ton öffnet; der Feed liest und verbraucht die Werte zusammen mit `pending`.
    var reuseSoundURL: URL?
    var reuseSoundTitle = ""
    var reuseSoundSourceVideoId: String?
    var reuseSoundSourceUid: String?
    var reuseSoundSourceUsername: String?
}
