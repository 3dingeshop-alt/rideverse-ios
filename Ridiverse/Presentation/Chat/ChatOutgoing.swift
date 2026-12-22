import SwiftUI

/// Eine sofort angezeigte Nachricht, die noch gesendet wird oder nicht ankam. Die ID ist auch die ID in Firestore.
struct ChatOutgoing: Identifiable, Equatable {
    let id: String
    let text: String
    var failed = false

    init(text: String) {
        self.id = UUID().uuidString
        self.text = text
    }
}

/// Eigene Blase mit „wird gesendet“ bzw. „nicht gesendet“ samt Wiederholen und Verwerfen.
struct ChatOutgoingBubble: View {
    let item: ChatOutgoing
    let retry: () -> Void
    let discard: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.text)
                    .font(.body).foregroundColor(AppColor.onBrand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(item.failed ? 0.5 : 0.75)
                if item.failed {
                    HStack(spacing: RVSpacing.m) {
                        Label(featureText("Nicht gesendet", "Not sent"), systemImage: "exclamationmark.circle.fill")
                            .foregroundColor(AppColor.error)
                        Button(featureText("Erneut", "Retry"), action: retry).foregroundColor(AppColor.accent)
                        Button(featureText("Verwerfen", "Discard"), action: discard).foregroundColor(AppColor.textSecondary)
                    }
                    .font(.caption.weight(.semibold))
                } else {
                    Label(featureText("Wird gesendet", "Sending"), systemImage: "clock")
                        .font(.caption2).foregroundColor(AppColor.textSecondary)
                }
            }
        }
    }
}
