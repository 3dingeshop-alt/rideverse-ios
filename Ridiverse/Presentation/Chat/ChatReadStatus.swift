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

    /// Höhe wächst mit der Schriftgröße des Geräts, passend zur Uhrzeit daneben.
    @ScaledMetric(relativeTo: .caption2) private var height: CGFloat = 8

    var body: some View {
        // V3 wie WhatsApp: ein Haken = gesendet, zwei Haken = gelesen. Die Unterkante sitzt auf der Grundlinie der Uhrzeit.
        ChatCheckMarks(double: status == .read)
            .stroke(color, style: StrokeStyle(lineWidth: height * 0.19, lineCap: .round, lineJoin: .round))
            .frame(width: height * (status == .read ? 1.75 : 1.25), height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(status == .read ? featureText("Gelesen", "Read") : featureText("Gesendet", "Sent")))
    }

    private var color: Color {
        if onBubble { return status == .read ? AppColor.onBrand : AppColor.onBrand.opacity(0.65) }
        return status == .read ? AppColor.accent : AppColor.textSecondary
    }
}

/// Ein bzw. zwei ineinandergeschobene Haken. Vom zweiten fehlt der kurze Schenkel zur Hälfte, damit sich nichts kreuzt.
private struct ChatCheckMarks: Shape {
    let double: Bool

    func path(in rect: CGRect) -> Path {
        // Raster in Höhen: ein Haken ist 1,25 breit, der zweite um 0,5 nach rechts versetzt.
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.height, y: rect.minY + y * rect.height) }
        var path = Path()
        path.move(to: point(0.05, 0.55))
        path.addLine(to: point(0.4, 0.9))
        path.addLine(to: point(1.2, 0.1))
        if double {
            path.move(to: point(0.75, 0.75))
            path.addLine(to: point(0.9, 0.9))
            path.addLine(to: point(1.7, 0.1))
        }
        return path
    }
}
