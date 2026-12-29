import SwiftUI

/// Ein Treffer aus `searchCommunityFeed`. Bild, Likes und Datum liefert erst der neue Server; ohne sie bleibt die Zelle schlicht.
struct SearchHit: Identifiable {
    let collection: String
    let sourceId: String
    let title: String
    let username: String
    let imageUrl: URL?
    let avatarUrl: String?
    let likes: Int
    let created: Date?
    var id: String { collection + ":" + sourceId }

    init(_ row: [String: Any]) {
        collection = row.featureString("collection")
        sourceId = row.featureString("id")
        title = row.featureString("title")
        username = row.featureString("username")
        imageUrl = URL(string: row.featureString("imageUrl"))
        let avatar = row.featureString("avatarUrl")
        avatarUrl = avatar.isEmpty ? nil : avatar
        likes = (row["likeCount"] as? NSNumber)?.intValue ?? 0
        let millis = (row["createdAtEpochMillis"] as? NSNumber)?.doubleValue ?? 0
        created = millis > 0 ? Date(timeIntervalSince1970: millis / 1000) : nil
    }

    /// Schon geladener Inhalt: erscheint ohne Umweg über den Server.
    init(item: FeedItem) {
        collection = item.isVideo ? "shorts" : "posts"
        sourceId = item.id
        username = item.authorUsername
        avatarUrl = item.authorAvatarUrl
        likes = item.likeCount
        created = Date(timeIntervalSince1970: Double(item.createdAtEpochMillis) / 1000)
        switch item {
        case .video(let short):
            title = short.caption
            imageUrl = short.thumbnailUrl.flatMap { URL(string: $0) }
        case .post(let post):
            title = post.text
            imageUrl = post.imageUrl.flatMap { URL(string: $0) }
        }
    }

    /// Autor eines schon geladenen Inhalts.
    init(authorOf item: FeedItem) {
        collection = "users"
        sourceId = item.authorUid
        title = ""
        username = item.authorUsername
        imageUrl = nil
        avatarUrl = item.authorAvatarUrl
        likes = 0
        created = nil
    }

    /// Sofortige Treffer aus dem geladenen Feed: erst Personen, dann Inhalte.
    static func local(_ query: String, in items: [FeedItem]) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: CharacterSet(charactersIn: " #@"))
        guard needle.count >= 2 else { return [] }
        func matches(_ text: String) -> Bool { text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        var known = Set<String>()
        let people = items.filter { matches($0.authorUsername) && known.insert($0.authorUid).inserted }.map { SearchHit(authorOf: $0) }
        let content = items.map { SearchHit(item: $0) }.filter { matches($0.title) || matches($0.username) }.sorted { $0.likes > $1.likes }
        return people + content
    }
}

/// Die letzten Suchbegriffe, nur auf diesem Gerät.
@MainActor final class SearchHistory: ObservableObject {
    private static let key = "rideverse.searchHistory"
    @Published private(set) var entries = UserDefaults.standard.stringArray(forKey: "rideverse.searchHistory") ?? []

    func add(_ value: String) { save([value] + entries.filter { $0.caseInsensitiveCompare(value) != .orderedSame }) }
    func remove(_ value: String) { save(entries.filter { $0 != value }) }
    private func save(_ values: [String]) {
        entries = Array(values.prefix(20))
        UserDefaults.standard.set(entries, forKey: Self.key)
    }
}

struct SearchUserRow: View {
    let hit: SearchHit

    var body: some View {
        HStack(spacing: RVSpacing.m) {
            AuthorAvatar(avatarUrl: hit.avatarUrl, username: hit.username, size: 48, uid: hit.sourceId)
            Text("@" + hit.username).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundColor(AppColor.textSecondary)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
        .contentShape(Rectangle())
    }
}

struct SearchGridCell: View {
    let hit: SearchHit
    /// Der Inhalt wird gerade geholt.
    var opening = false

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            // Die leere Fläche bestimmt die Größe; das Bild liegt nur darauf und kann die Spalte nicht verbreitern.
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    if let url = hit.imageUrl {
                        CachedAsyncImage(url: url, maxPixels: 720) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() } else { RVImagePlaceholder() }
                        }
                    } else {
                        ZStack {
                            AppColor.surfaceElevated
                            if hit.collection == "shorts" {
                                Image(systemName: "play.fill").font(.title).foregroundColor(AppColor.textSecondary)
                            } else {
                                Text(hit.title).font(.footnote).foregroundColor(AppColor.textPrimary).lineLimit(8).padding(RVSpacing.m)
                            }
                        }
                    }
                }
                .overlay {
                    if opening { ZStack { Color.black.opacity(0.35); ProgressView().tint(.white) } }
                }
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            Text(hit.title).font(.footnote).foregroundColor(AppColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
            HStack(spacing: RVSpacing.xs) {
                AuthorAvatar(avatarUrl: hit.avatarUrl, username: hit.username, size: 20)
                Text(hit.username).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "heart.fill").foregroundColor(AppColor.heart)
                Text(hit.likes.compactCount)
            }
            .font(.caption2).foregroundColor(AppColor.textSecondary)
            if let created = hit.created {
                Text(created, format: .relative(presentation: .numeric)).font(.caption2).foregroundColor(AppColor.textSecondary)
            }
        }
        .contentShape(Rectangle())
    }
}
