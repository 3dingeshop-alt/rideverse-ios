import SwiftUI

/// Likes-Gesamtzähler eines Profils. Zeigt den Wert des Servers (`userStats`), sobald er vorliegt; sonst bleibt die bisherige
/// Summe der geladenen Inhalte. Ein Serverwert, der unter dieser Summe liegt (Nachberechnung noch nicht gelaufen), wird nicht
/// angezeigt: dann gilt die größere Zahl. Reine Anzeige, keine Schreibzugriffe.
@MainActor
final class ProfileLikeTotal: ObservableObject {
    @Published private(set) var serverValue: Int?

    func load(uid: String) async {
        serverValue = nil
        let value = await UserStatsRepository.shared.likesReceived(uid: uid)
        guard !Task.isCancelled else { return }
        serverValue = value
    }

    func display(localSum: Int) -> Int64 {
        Int64(max(localSum, serverValue ?? 0))
    }
}
