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

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            // Die leere Fläche bestimmt die Größe; das Bild liegt nur darauf und kann die Spalte nicht verbreitern.
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    if let url = hit.imageUrl {
                        CachedAsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceElevated }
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
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.s, style: .continuous))
            Text(hit.title).font(.footnote).foregroundColor(AppColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
            HStack(spacing: RVSpacing.xs) {
                AuthorAvatar(avatarUrl: hit.avatarUrl, username: hit.username, size: 20)
                Text(hit.username).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "heart")
                Text("\(hit.likes)")
            }
            .font(.caption2).foregroundColor(AppColor.textSecondary)
            if let created = hit.created {
                Text(created, format: .relative(presentation: .numeric)).font(.caption2).foregroundColor(AppColor.textSecondary)
            }
        }
        .contentShape(Rectangle())
    }
}
