import Foundation
import FirebaseAuth
import FirebaseFunctions

/// Antwort von `getSponsorStatus` (Vertrag: release-artifacts/V2-Umbau-Vertrag-Sponsoren.md §2.2).
/// Für Nicht-Sponsoren ist nur `isSponsor == false` gesetzt. Den Status und das Kontingent entscheidet allein der Server.
struct SponsorStatus: Equatable {
    var isSponsor = false
    var name = ""
    var approved = false
    var canUpload = false
    var monthlyQuota = 0
    var remaining = 0
    var resetsAtEpochMillis: Int64 = 0
    var linkUrl: String?

    static let notSponsor = SponsorStatus()

    init() {}

    init(data: [String: Any]) {
        isSponsor = data["isSponsor"] as? Bool ?? false
        guard isSponsor else { return }
        name = data["name"] as? String ?? ""
        approved = (data["status"] as? String) == "approved"
        canUpload = data["canUpload"] as? Bool ?? false
        monthlyQuota = (data["monthlyQuota"] as? NSNumber)?.intValue ?? 0
        remaining = max(0, (data["remaining"] as? NSNumber)?.intValue ?? 0)
        resetsAtEpochMillis = (data["resetsAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        linkUrl = data["linkUrl"] as? String
    }
}

/// Ein Eintrag des Showcase (`listShowcase`, Vertrag §2.4). Zähler sind Serverstand mit bis zu 5 Minuten Verzögerung.
struct ShowcaseItem: Identifiable, Equatable {
    let id: String
    let videoUrl: String
    let thumbnailUrl: String?
    let caption: String
    let durationSeconds: Int
    let vehicleCategory: VehicleCategory
    let createdAtEpochMillis: Int64
    let authorUid: String
    let authorUsername: String
    let authorAvatarUrl: String?
    let sponsorId: String
    let sponsorName: String
    let sponsorLinkUrl: String?
    let likeCount: Int
    let commentCount: Int
    let viewCount: Int64

    init?(data: [String: Any]) {
        guard let id = data["id"] as? String, !id.isEmpty,
              let videoUrl = data["videoUrl"] as? String, !videoUrl.isEmpty else { return nil }
        self.id = id
        self.videoUrl = videoUrl
        thumbnailUrl = data["thumbnailUrl"] as? String
        caption = data["caption"] as? String ?? ""
        durationSeconds = (data["durationSeconds"] as? NSNumber)?.intValue ?? 0
        vehicleCategory = VehicleCategory.decode(data)
        createdAtEpochMillis = (data["createdAtEpochMillis"] as? NSNumber)?.int64Value ?? 0
        authorUid = data["authorUid"] as? String ?? ""
        let username = data["authorUsername"] as? String ?? ""
        authorUsername = username
        authorAvatarUrl = data["authorAvatarUrl"] as? String
        sponsorId = data["sponsorId"] as? String ?? authorUid
        let name = data["sponsorName"] as? String ?? ""
        sponsorName = name.isEmpty ? username : name
        sponsorLinkUrl = data["sponsorLinkUrl"] as? String
        likeCount = (data["likeCount"] as? NSNumber)?.intValue ?? 0
        commentCount = (data["commentCount"] as? NSNumber)?.intValue ?? 0
        viewCount = (data["viewCount"] as? NSNumber)?.int64Value ?? 0
    }

    /// Dasselbe Video als normaler Feed-Eintrag, damit der gewöhnliche Player es abspielt (mit „Gesponsert“-Kennzeichnung).
    var asShort: ShortVideo {
        var short = ShortVideo(
            id: id, authorUid: authorUid, authorUsername: authorUsername, authorAvatarUrl: authorAvatarUrl,
            vehicleCategory: vehicleCategory, videoUrl: videoUrl, thumbnailUrl: thumbnailUrl, caption: caption,
            durationSeconds: durationSeconds, likeCount: likeCount, commentCount: commentCount,
            viewCount: viewCount, createdAtEpochMillis: createdAtEpochMillis
        )
        short.isSponsored = true
        short.sponsorName = sponsorName
        short.sponsorLinkUrl = sponsorLinkUrl
        return short
    }
}

struct ShowcasePage: Equatable {
    let items: [ShowcaseItem]
    let nextCursor: String?
}

/// Sponsoren-Showcase und Sponsor-Verwaltung (Cloud Functions, Region europe-west3). Keine direkten Firestore-Zugriffe:
/// `sponsors/*` ist für Clients gesperrt. Der Status wird kurz je Konto zwischengespeichert (kein Dauerabruf).
actor SponsorRepository {
    static let shared = SponsorRepository()

    private static let statusCacheSeconds: TimeInterval = 120
    private var cachedStatus: (uid: String, at: Date, status: SponsorStatus)?

    private var functions: Functions { Functions.functions(region: "europe-west3") }

    /// Eigener Sponsor-Status. `forceRefresh` nach Upload oder Rückkehr aus der Verwaltung.
    func status(forceRefresh: Bool = false) async throws -> SponsorStatus {
        guard let uid = Auth.auth().currentUser?.uid else { return .notSponsor }
        if !forceRefresh, let cachedStatus, cachedStatus.uid == uid,
           Date().timeIntervalSince(cachedStatus.at) < Self.statusCacheSeconds { return cachedStatus.status }
        let payload: [String: Any] = [:]
        let result = try await functions.httpsCallable("getSponsorStatus").call(payload)
        let status = SponsorStatus(data: result.data as? [String: Any] ?? [:])
        cachedStatus = (uid, Date(), status)
        return status
    }

    func invalidateStatus() { cachedStatus = nil }

    /// Eine Seite des Showcase (1–30 Einträge). `cursor` = `nextCursor` der Vorseite, unverändert.
    func listShowcase(cursor: String?, limit: Int = 12) async throws -> ShowcasePage {
        var payload: [String: Any] = ["limit": min(30, max(1, limit))]
        if let cursor { payload["cursor"] = cursor }
        let result = try await functions.httpsCallable("listShowcase").call(payload)
        let data = result.data as? [String: Any] ?? [:]
        let rows = data["items"] as? [[String: Any]] ?? []
        let next = data["nextCursor"] as? String
        return ShowcasePage(items: rows.compactMap { ShowcaseItem(data: $0) }, nextCursor: (next?.isEmpty ?? true) ? nil : next)
    }

    /// Löscht ein Sponsor-Video (Sponsor selbst oder Admin). Das Monatskontingent wird nicht zurückgegeben.
    func deleteSponsorVideo(shortId: String) async throws {
        _ = try await functions.httpsCallable("deleteSponsorVideo").call(["shortId": shortId])
        invalidateStatus()
    }

    /// Nur Admin: Sponsor anlegen, ändern oder sperren (`setSponsor`). Nicht übergebene Felder bleiben unverändert.
    func setSponsor(uid: String, enabled: Bool, name: String?, quota: Int?, linkUrl: String??) async throws {
        var payload: [String: Any] = ["uid": uid, "enabled": enabled]
        if let name { payload["name"] = name }
        if let quota { payload["quota"] = quota }
        if let linkChange = linkUrl {
            if let value = linkChange { payload["linkUrl"] = value } else { payload["linkUrl"] = NSNull() }
        }
        _ = try await functions.httpsCallable("setSponsor").call(payload)
        invalidateStatus()
    }
}
