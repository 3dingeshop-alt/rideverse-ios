import SwiftUI

/// Gemerkte Termine (Stern): nur auf diesem Gerät, in UserDefaults. Keine Server-Daten, keine Zähler.
@MainActor final class ZweitaktFavorites: ObservableObject {
    static let shared = ZweitaktFavorites()
    private static let key = "zweitakt.favorites.v1"
    private static let maxCount = 200

    @Published private(set) var ids: [String]

    private init() { ids = UserDefaults.standard.stringArray(forKey: Self.key) ?? [] }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids = Array((ids + [id]).suffix(Self.maxCount)) }
        UserDefaults.standard.set(ids, forKey: Self.key)
        // Ohne Stern auch keine Erinnerung mehr.
        if !ids.contains(id) { ZweitaktReminders.shared.remove(id) }
    }
}

/// Sternknopf: merkt einen Termin bzw. nimmt ihn wieder heraus.
struct ZweitaktStarButton: View {
    let eventId: String
    @ObservedObject private var favorites = ZweitaktFavorites.shared

    var body: some View {
        let on = favorites.contains(eventId)
        Button {
            RVHaptic.light()
            favorites.toggle(eventId)
        } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(on ? AppColor.gold : AppColor.textSecondary)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? featureText("Aus Gemerkten entfernen", "Remove from saved") : featureText("Termin merken", "Save event"))
    }
}
