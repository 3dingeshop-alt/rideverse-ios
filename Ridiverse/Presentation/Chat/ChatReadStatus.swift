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
    /// V3: auf der eigenen (farbigen) Blase hell statt Akzentfarbe, damit der Haken lesbar bleibt.
    var onBubble: Bool = false

    var body: some View {
        // V3 wie WhatsApp: ein Haken = gesendet, zwei Haken = gelesen.
        HStack(spacing: -5) {
            Image(systemName: "checkmark")
            if status == .read { Image(systemName: "checkmark") }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundColor(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status == .read ? featureText("Gelesen", "Read") : featureText("Gesendet", "Sent")))
    }

    private var color: Color {
        if onBubble { return status == .read ? AppColor.onBrand : AppColor.onBrand.opacity(0.65) }
        return status == .read ? AppColor.accent : AppColor.textSecondary
    }
}
