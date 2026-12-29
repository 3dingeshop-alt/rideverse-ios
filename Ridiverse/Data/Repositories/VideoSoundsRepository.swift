import Foundation
import FirebaseFunctions

struct VideoSound: Identifiable {
    let id: String
    let title: String
    let creator: String
    let creatorUid: String
    let videoUrl: String
    let thumbnailUrl: String?
    let duration: Double
    var useCount = 0
    var likeCount = 0
    var createdAt: Double = 0
}
struct VideoSoundCatalog { let available: Bool; let sounds: [VideoSound] }

/// Sounds aus bestehenden RideVerse-Videos zum Wiederverwenden (#73, wie bei TikTok). Ersetzt die frühere
/// externe CC0-Bibliothek (Freesound/Wikimedia Commons): die Serverfunktion schlägt jetzt Originaltöne aus
/// Videos vor, die ihr Autor zur Wiederverwendung freigegeben hat.
final class VideoSoundsRepository {
    func list(query: String = "") async throws -> VideoSoundCatalog {
        let response = try await Functions.functions(region: "europe-west3").httpsCallable("getReusableSounds").call(query.isEmpty ? [:] : ["query": query])
        guard let data = response.data as? [String: Any] else { throw URLError(.badServerResponse) }
        let sounds = (data["sounds"] as? [[String: Any]] ?? []).compactMap { row -> VideoSound? in
            guard let id = row["id"] as? String, let videoUrl = row["videoUrl"] as? String else { return nil }
            return VideoSound(id: id, title: row["title"] as? String ?? "", creator: row["creator"] as? String ?? "",
                creatorUid: row["creatorUid"] as? String ?? "", videoUrl: videoUrl,
                thumbnailUrl: VideoCover.address(thumbnail: row["thumbnailUrl"] as? String, video: videoUrl), duration: (row["duration"] as? NSNumber)?.doubleValue ?? 0,
                useCount: (row["useCount"] as? NSNumber)?.intValue ?? 0, likeCount: (row["likeCount"] as? NSNumber)?.intValue ?? 0,
                createdAt: (row["createdAt"] as? NSNumber)?.doubleValue ?? 0)
        }
        return VideoSoundCatalog(available: data["available"] as? Bool == true, sounds: sounds)
    }
}
