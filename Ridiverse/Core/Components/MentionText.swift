import SwiftUI

/// Text mit antippbaren „@Name“-Erwähnungen: Ein Tipp öffnet das Profil der erwähnten Person (21.12.2026).
/// Der Name wird über die Community-Suche auf die Firebase-UID aufgelöst; es gibt nur bei genauem Treffer ein Profil.
enum MentionLinker {
    static let scheme = "rideverse-mention"
    private static let pattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_])@([\\p{L}\\p{N}_.\\-]{2,40})")

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let pattern else { return result }
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let nameRange = Range(match.range(at: 1), in: text), let whole = Range(match.range, in: text),
                  let attributed = Range(whole, in: result) else { continue }
            var components = URLComponents(); components.scheme = scheme; components.host = "user"
            components.queryItems = [URLQueryItem(name: "name", value: String(text[nameRange]))]
            if let url = components.url { result[attributed].link = url; result[attributed].font = .subheadline.weight(.bold) }
        }
        return result
    }

    static func name(from url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "name" })?.value
    }
}

private struct MentionOpener: ViewModifier {
    @State private var uid: String?
    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard let name = MentionLinker.name(from: url) else { return .systemAction }
                Task {
                    let hits = (try? await ActivityRepository().users(matching: name)) ?? []
                    if let hit = hits.first(where: { $0.username.caseInsensitiveCompare(name) == .orderedSame }) { uid = hit.sourceId }
                }
                return .handled
            })
            .sheet(isPresented: Binding(get: { uid != nil }, set: { if !$0 { uid = nil } })) {
                if let uid { NavigationStack { UserProfileView(uid: uid) } }
            }
    }
}

extension View {
    /// Macht „@Name“-Links in Texten dieser View tippbar (öffnet das Profil).
    func opensMentionedProfiles() -> some View { modifier(MentionOpener()) }
}
