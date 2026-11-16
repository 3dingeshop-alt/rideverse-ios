import Foundation
import FirebaseFunctions

struct VideoSound: Identifiable {
    let id: String
    let title: String
    let creator: String
    let previewUrl: String
    let sourceUrl: String
    let duration: Double
    let license: String
}
struct VideoSoundCatalog { let available: Bool; let sounds: [VideoSound] }

/// Prepared provider interface. Activation and licenses are controlled by the server.
final class VideoSoundsRepository {
    func search(query: String) async throws -> VideoSoundCatalog {
        let response = try await Functions.functions(region: "europe-west3").httpsCallable("getVideoSounds").call(["query": query])
        guard let data = response.data as? [String: Any] else { throw URLError(.badServerResponse) }
        let sounds = (data["sounds"] as? [[String: Any]] ?? []).compactMap { row -> VideoSound? in
            guard let id = row["id"] as? String, let preview = row["previewUrl"] as? String else { return nil }
            return VideoSound(id: id, title: row["title"] as? String ?? "", creator: row["creator"] as? String ?? "", previewUrl: preview,
                sourceUrl: row["sourceUrl"] as? String ?? "", duration: (row["duration"] as? NSNumber)?.doubleValue ?? 0, license: row["license"] as? String ?? "")
        }
        return VideoSoundCatalog(available: data["available"] as? Bool == true, sounds: sounds)
    }
}
