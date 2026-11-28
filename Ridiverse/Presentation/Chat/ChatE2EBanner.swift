import SwiftUI

/// V3: Hinweis oben im Chatverlauf, sobald der Chat Ende-zu-Ende-verschlüsselt ist (wie bei WhatsApp).
struct ChatE2EBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: RVSpacing.s) {
            Image(systemName: "lock.fill").font(.caption.weight(.bold))
            Text(featureText("Nachrichten in diesem Chat sind Ende-zu-Ende-verschlüsselt. Niemand außerhalb des Chats kann sie lesen – auch RideVerse nicht. Wer eine Nachricht meldet, gibt sie zur Prüfung frei.",
                             "Messages in this chat are end-to-end encrypted. No one outside the chat can read them – not even RideVerse. Reporting a message shares it for review."))
                .font(.caption)
                .multilineTextAlignment(.leading)
        }
        .foregroundColor(AppColor.warning)
        .padding(.horizontal, RVSpacing.m)
        .padding(.vertical, RVSpacing.s)
        .background(AppColor.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: RVRadius.s + 2, style: .continuous))
        .padding(.horizontal, RVSpacing.xl)
        .padding(.vertical, RVSpacing.s)
        .accessibilityElement(children: .combine)
    }
}
