import Foundation

/// Hashtag-Vorschläge beim Veröffentlichen: die zuletzt wirklich verwendeten aus den geladenen Videos und Beiträgen,
/// aufgefüllt mit festen Vorschlägen zur Fahrzeugart.
enum HashtagSuggestions {
    static let count = 8

    /// Neueste zuerst, ohne Doppelte (Groß-/Kleinschreibung egal). `items` enthält nur Sichtbares.
    static func recent(_ items: [FeedItem], fallback: [String]) -> [String] {
        var dated: [(Int64, [String])] = []
        for item in items {
            switch item {
            case .video(let video): dated.append((video.createdAtEpochMillis, tags(video.caption)))
            case .post(let post): dated.append((post.createdAtEpochMillis, tags(post.text)))
            }
        }
        var seen = Set<String>()
        var result: [String] = []
        for tag in dated.sorted(by: { $0.0 > $1.0 }).flatMap({ $0.1 }) + fallback where result.count < count {
            if seen.insert(tag.lowercased()).inserted { result.append(tag) }
        }
        return result
    }

    private static func tags(_ text: String) -> [String] {
        text.matches(of: /#[\p{L}\p{N}_]+/).map { String($0.output) }.filter { $0.count >= 3 && $0.count <= 30 }
    }
}
