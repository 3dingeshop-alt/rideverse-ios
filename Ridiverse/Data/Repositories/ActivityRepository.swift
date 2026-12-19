import Foundation
import FirebaseFunctions

/// Ein Eintrag im Postfach unter „Aktivitäten“ (bisher: Erwähnungen).
struct ActivityItem: Identifiable {
    let id: String
    let actorUid: String
    let actorName: String
    let actorAvatarUrl: String?
    let isVideo: Bool
    let contentId: String
    let contentAuthorUid: String
    let text: String
    let created: Date
    let read: Bool

    init(_ row: [String: Any]) {
        id = row["id"] as? String ?? ""
        actorUid = row["actorUid"] as? String ?? ""
        actorName = row["actorName"] as? String ?? ""
        let avatar = row["actorAvatarUrl"] as? String ?? ""
        actorAvatarUrl = avatar.isEmpty ? nil : avatar
        isVideo = row["kind"] as? String == "short"
        contentId = row["contentId"] as? String ?? ""
        contentAuthorUid = row["contentAuthorUid"] as? String ?? ""
        text = row["text"] as? String ?? ""
        created = Date(timeIntervalSince1970: ((row["createdAtEpochMillis"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        read = row["read"] as? Bool ?? false
    }

    var content: FeedItem {
        let data: [String: Any] = ["authorUid": contentAuthorUid]
        return isVideo ? .video(ShortVideo(id: contentId, data: data)) : .post(Post(id: contentId, data: data))
    }
}

struct ActivityRepository {
    func load(markRead: Bool) async throws -> (items: [ActivityItem], unread: Int) {
        let result = try await Functions.functions(region: "europe-west3").httpsCallable("getActivities").call(["markRead": markRead])
        let data = result.data as? [String: Any] ?? [:]
        let rows = data["items"] as? [[String: Any]] ?? []
        return (rows.map(ActivityItem.init), (data["unread"] as? NSNumber)?.intValue ?? 0)
    }

    /// Nutzervorschläge für „@…“ über die vorhandene Suche.
    func users(matching query: String) async throws -> [SearchHit] {
        let result = try await Functions.functions(region: "europe-west3").httpsCallable("searchCommunityFeed").call(["query": query])
        let rows = (result.data as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return rows.map(SearchHit.init).filter { $0.collection == "users" }
    }
}
