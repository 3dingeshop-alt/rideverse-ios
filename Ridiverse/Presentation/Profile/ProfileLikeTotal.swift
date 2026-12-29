import SwiftUI

/// Likes-Gesamtzähler eines Profils. Zeigt den Wert des Servers (`userStats`), sobald er vorliegt; sonst bleibt die bisherige
/// Summe der geladenen Inhalte. Ein Serverwert, der unter dieser Summe liegt (Nachberechnung noch nicht gelaufen), wird nicht
/// angezeigt: dann gilt die größere Zahl. Reine Anzeige, keine Schreibzugriffe.
@MainActor
final class ProfileLikeTotal: ObservableObject {
    @Published private(set) var serverValue: Int?

    private var loadedUid: String?

    func load(uid: String) async {
        // Beim Zurückkehren bleibt die Zahl stehen, bis die neue da ist.
        if loadedUid != uid { serverValue = nil; loadedUid = uid }
        let value = await UserStatsRepository.shared.likesReceived(uid: uid)
        guard !Task.isCancelled else { return }
        if let value { serverValue = value }
    }

    func display(localSum: Int) -> Int64 {
        Int64(max(localSum, serverValue ?? 0))
    }
}
