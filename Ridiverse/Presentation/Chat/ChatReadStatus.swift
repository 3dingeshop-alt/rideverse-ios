import SwiftUI

/// V3: Lesestatus eigener Nachrichten im 1:1-Chat (✓ gesendet, ✓✓ gelesen). Spiegel zu Android `ChatReadStatus.kt`.
/// Ohne Server und ohne zusätzliche Reads: Der Gesprächsdatensatz wird im Chat ohnehin beobachtet und enthält in `readAt`
/// den Zeitpunkt, zu dem die andere Person den Chat zuletzt gelesen hat. Gruppen zeigen keinen Lesestatus.
enum ChatReadStatus {
    case sent, read

    /// Gelesen, sobald die andere Person den Chat nach dem Senden geöffnet hat.
    static func of(messageAt: Int64, otherReadAt: Int64?) -> ChatReadStatus {
        guard let otherReadAt, otherReadAt > 0, messageAt > 0, messageAt <= otherReadAt else { return .sent }
        return .read
    }
}

struct ChatReadStatusIcon: View {
    let status: ChatReadStatus

    var body: some View {
        Image(systemName: status == .read ? "checkmark.circle.fill" : "checkmark")
            .font(.caption2.weight(.semibold))
            .foregroundColor(status == .read ? AppColor.accent : AppColor.textSecondary)
            .accessibilityLabel(Text(status == .read ? featureText("Gelesen", "Read") : featureText("Gesendet", "Sent")))
    }
}
