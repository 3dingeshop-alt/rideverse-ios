import Foundation
import FirebaseFunctions

/// Video zu einem Treffen. Status und Prüfrecht entscheidet allein der Server (`functions/event-videos.js`).
struct EventVideo: Identifiable, Hashable {
    var id: String { videoId }
    let videoId: String
    let eventName: String
    let eventDate: String
    let status: String
    let uploaderUid: String
    let username: String
    let caption: String
    let thumbnailUrl: String?

    init?(data: [String: Any]) {
        guard let videoId = data["videoId"] as? String, let uploaderUid = data["uploaderUid"] as? String else { return nil }
        self.videoId = videoId; self.uploaderUid = uploaderUid
        eventName = data["eventName"] as? String ?? ""
        eventDate = data["eventDate"] as? String ?? ""
        status = data["status"] as? String ?? "PENDING"
        username = data["username"] as? String ?? ""
        caption = data["caption"] as? String ?? ""
        thumbnailUrl = data["thumbnailUrl"] as? String
    }
}

final class EventVideoRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    func videos(eventId: String) async throws -> (videos: [EventVideo], canReview: Bool) {
        let data = try await call("listEventVideos", ["eventId": eventId])
        return (parse(data), data["canReview"] as? Bool ?? false)
    }

    /// Wartende Einreichungen; wirft für alle außer Zweitaktkalender und Admin.
    func pending() async throws -> [EventVideo] { parse(try await call("listPendingEventVideos", [:])) }

    func submit(videoId: String, eventId: String) async throws {
        _ = try await call("submitEventVideo", ["videoId": videoId, "eventId": eventId])
    }

    func review(videoId: String, approve: Bool) async throws {
        _ = try await call("reviewEventVideo", ["videoId": videoId, "approve": approve])
    }

    private func call(_ name: String, _ payload: [String: Any]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(payload).data as? [String: Any] ?? [:]
    }

    private func parse(_ data: [String: Any]) -> [EventVideo] {
        (data["videos"] as? [[String: Any]] ?? []).compactMap { EventVideo(data: $0) }
    }
}
