import Foundation
import FirebaseFunctions

struct RideStory: Identifiable {
    let id: String
    let uid: String
    let name: String
    let image: String
    let avatar: String?
    /// Nur bei Video-Storys; `image` ist dann das Vorschaubild.
    let video: String?
    let videoSeconds: Double?
    var reported: Bool
    let expires: Double
    init?(_ row: [String: Any]) {
        guard let id = row["id"] as? String, let uid = row["authorUid"] as? String,
              let image = row["imageUrl"] as? String, let expires = row["expiresAtEpochMillis"] as? NSNumber else { return nil }
        self.id = id; self.uid = uid; self.image = image; self.expires = expires.doubleValue
        reported = row["isReported"] as? Bool ?? false
        video = row["videoUrl"] as? String
        videoSeconds = (row["videoDurationMillis"] as? NSNumber).map { $0.doubleValue / 1000 }
        name = row["authorUsername"] as? String ?? "RideVerse"; avatar = row["authorAvatarUrl"] as? String
    }
}

final class StoryRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }
    func list() async throws -> [RideStory] {
        let result = try await functions.httpsCallable("listStories").call()
        return ((result.data as? [String: Any])?["stories"] as? [[String: Any]] ?? []).compactMap(RideStory.init)
    }
    func publish(_ image: Data, expectedUid: String) async throws { _ = try await functions.httpsCallable("publishStory").call(["imageBase64": image.base64EncodedString(), "expectedUid": expectedUid]) }
    func publishVideo(_ video: Data, poster: Data, expectedUid: String) async throws {
        let callable = functions.httpsCallable("publishStory")
        callable.timeoutInterval = 120
        _ = try await callable.call(["imageBase64": poster.base64EncodedString(), "videoBase64": video.base64EncodedString(), "expectedUid": expectedUid])
    }
    /// Meldet den Aufruf; liefert Like-Zahl und eigenen Like, beim Ersteller auch die Aufrufe.
    func view(_ id: String) async throws -> [String: Any] { try await row("viewStory", ["id": id]) }
    func setLike(_ id: String, liked: Bool) async throws -> [String: Any] { try await row("setStoryLike", ["id": id, "liked": liked]) }
    func audience(_ id: String) async throws -> [String: Any] { try await row("listStoryAudience", ["id": id]) }
    private func row(_ name: String, _ data: [String: Any]) async throws -> [String: Any] {
        try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
    }
    func delete(_ id: String) async throws { _ = try await functions.httpsCallable("deleteStory").call(["id": id]) }
    func report(_ id: String, reason: String) async throws { _ = try await functions.httpsCallable("submitContentReport").call(["targetType": "story", "targetId": id, "reason": reason]) }
}
