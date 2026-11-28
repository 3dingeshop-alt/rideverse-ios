import Foundation
import FirebaseAuth
import FirebaseFunctions

/// V3: Reichweite für Sponsoren (Server: `recordSponsorEvents`, functions/sponsor-stats.js). Spiegel zu Android `SponsorReachTracker`.
/// Sammelt je App-Sitzung sichtbare Sponsor-Videos und geöffnete Sponsor-Links und sendet sie gebündelt: frühestens
/// `flushDelay` nach dem ersten Ereignis oder sofort ab `flushAt` Ereignissen. Jedes Video zählt je Sitzung höchstens einmal.
actor SponsorReach {
    static let shared = SponsorReach()

    private static let flushDelay: UInt64 = 90 * 1_000_000_000
    private static let flushAt = 10
    private static let maxViews = 30
    private static let maxClicks = 10

    private var seenViews = Set<String>()
    private var seenClicks = Set<String>()
    private var views: [String] = []
    private var clicks: [String] = []
    private var retried = false
    private var flushTask: Task<Void, Never>?

    private var functions: Functions { Functions.functions(region: "europe-west3") }

    func view(_ shortId: String) {
        guard !shortId.isEmpty, Auth.auth().currentUser != nil, seenViews.insert(shortId).inserted, views.count < Self.maxViews else { return }
        views.append(shortId)
        scheduleFlush()
    }

    func click(_ shortId: String) {
        guard !shortId.isEmpty, Auth.auth().currentUser != nil, seenClicks.insert(shortId).inserted, clicks.count < Self.maxClicks else { return }
        clicks.append(shortId)
        scheduleFlush()
    }

    private func scheduleFlush() {
        if views.count + clicks.count >= Self.flushAt {
            flushTask?.cancel(); flushTask = nil
            Task { await flush() }
        } else if flushTask == nil {
            flushTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.flushDelay)
                await self?.flush()
            }
        }
    }

    private func flush() async {
        flushTask = nil
        guard !views.isEmpty || !clicks.isEmpty else { return }
        let batchViews = views, batchClicks = clicks
        views = []; clicks = []
        do {
            _ = try await functions.httpsCallable("recordSponsorEvents").call(["views": batchViews, "clicks": batchClicks])
            retried = false
        } catch {
            // Netzfehler: genau einmal zurücklegen, danach verwerfen (Zahlen dürfen ausbleiben, nie doppelt gezählt werden).
            guard !retried else { retried = false; return }
            retried = true
            views = Array((batchViews + views).prefix(Self.maxViews))
            clicks = Array((batchClicks + clicks).prefix(Self.maxClicks))
        }
    }
}

/// V3: Antwort von `getSponsorStats`. Nur Anzeige; gezählt wird ausschließlich auf dem Server.
struct SponsorStats: Equatable {
    struct Item: Identifiable, Equatable {
        let id: String
        let caption: String
        let thumbnailUrl: String?
        let publishedAtEpochMillis: Int64
        let visible: Bool
        let views: Int64
        let linkClicks: Int64
        let likeCount: Int64
        let commentCount: Int64
    }

    var name = ""
    var views: Int64 = 0
    var linkClicks: Int64 = 0
    var likes: Int64 = 0
    var comments: Int64 = 0
    var items: [Item] = []

    init(data: [String: Any]) {
        func number(_ value: Any?) -> Int64 { max(0, (value as? NSNumber)?.int64Value ?? 0) }
        name = data["name"] as? String ?? ""
        let totals = data["totals"] as? [String: Any] ?? [:]
        views = number(totals["views"]); linkClicks = number(totals["linkClicks"])
        likes = number(totals["likes"]); comments = number(totals["comments"])
        items = (data["items"] as? [[String: Any]] ?? []).compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            return Item(id: id, caption: row["caption"] as? String ?? "", thumbnailUrl: row["thumbnailUrl"] as? String,
                        publishedAtEpochMillis: number(row["publishedAtEpochMillis"]), visible: row["visible"] as? Bool ?? false,
                        views: number(row["views"]), linkClicks: number(row["linkClicks"]),
                        likeCount: number(row["likeCount"]), commentCount: number(row["commentCount"]))
        }
    }
}

extension SponsorRepository {
    /// V3: Reichweite der eigenen Sponsor-Videos (nur Sponsoren; der Server hält sie 2 Minuten im Zwischenspeicher).
    func stats() async throws -> SponsorStats {
        let payload: [String: Any] = [:]
        let result = try await Functions.functions(region: "europe-west3").httpsCallable("getSponsorStats").call(payload)
        return SponsorStats(data: result.data as? [String: Any] ?? [:])
    }
}
