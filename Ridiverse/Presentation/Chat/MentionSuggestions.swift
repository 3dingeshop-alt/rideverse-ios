import SwiftUI

/// Vorschlagsleiste, sobald am Ende des Textes „@…“ steht. Ein Tipp setzt den vollständigen Namen ein.
struct MentionSuggestions: View {
    @Binding var text: String
    @State private var hits: [SearchHit] = []

    /// Der angefangene Name hinter dem letzten „@“ (ohne Leerzeichen), sonst nil.
    private var token: String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at != text.startIndex, !text[text.index(before: at)].isWhitespace { return nil }
        let rest = text[text.index(after: at)...]
        return rest.contains(where: { $0.isWhitespace }) ? nil : String(rest)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let token {
                if token.count < 2 {
                    Text(featureText("Tippe den Namen ein, den du erwähnen willst.", "Type the name you want to mention."))
                        .font(.caption).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(hits) { hit in
                            Button { insert(hit.username) } label: {
                                HStack(spacing: RVSpacing.m) {
                                    AuthorAvatar(avatarUrl: hit.avatarUrl, username: hit.username, size: 32)
                                    Text("@" + hit.username).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, RVSpacing.s).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            RVDivider()
                        }
                        if hits.isEmpty {
                            Text(featureText("Keine passende Person gefunden.", "No matching person found."))
                                .font(.caption).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, RVSpacing.s)
                        }
                    }
                }
            }
        }
        // Erst nach einer kurzen Tipppause suchen (der Server erlaubt 12 Suchen je Minute).
        .task(id: token ?? "") {
            guard let token, token.count >= 2 else { hits = []; return }
            do { try await Task.sleep(nanoseconds: 600_000_000) } catch { return }
            if let found = try? await ActivityRepository().users(matching: token), !Task.isCancelled { hits = Array(found.prefix(8)) }
        }
    }

    private func insert(_ name: String) {
        guard let at = text.lastIndex(of: "@") else { return }
        text = String(text[..<at]) + "@" + name + " "
        hits = []
    }
}
