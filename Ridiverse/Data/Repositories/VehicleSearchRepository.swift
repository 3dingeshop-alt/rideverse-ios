import UIKit
import FirebaseFunctions

/// Fahrzeugsuche („Vermisst“). Alle Daten laufen über Cloud Functions (`functions/vehicle-search.js`);
/// die App liest die Sammlungen nie direkt.
struct VehicleSearchSummary: Identifiable {
    let id: String
    let category: String
    let stolen: Bool
    let title: String
    let place: String
    let lastSeenAt: Date
    let expiresAt: Date
    let thumbnail: UIImage?
    let distanceMeters: Int?
    let status: String
    let hintCount: Int

    init?(_ row: [String: Any]) {
        guard let id = row["id"] as? String, let title = row["title"] as? String else { return nil }
        self.id = id
        self.title = title
        category = row["category"] as? String ?? ""
        stolen = row["stolen"] as? Bool ?? true
        place = row["place"] as? String ?? ""
        lastSeenAt = Date(millis: row["lastSeenAt"])
        expiresAt = Date(millis: row["expiresAt"])
        thumbnail = (row["thumbnail"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
        distanceMeters = (row["distanceMeters"] as? NSNumber)?.intValue
        status = row["status"] as? String ?? "active"
        hintCount = (row["hintCount"] as? NSNumber)?.intValue ?? 0
    }
}

struct VehicleSearchHint: Identifiable {
    let id: String
    let text: String
    let senderName: String?
    let createdAt: Date
}

struct VehicleSearchDetail {
    let summary: VehicleSearchSummary
    let details: String
    let frameLast4: String
    let policeReported: Bool
    let policeReference: String
    let mine: Bool
    let hidden: Bool
    /// Der Server entscheidet nach dem Alter, ob Telefon/E-Mail auf den Flyer dürfen.
    let contactAllowed: Bool
    let photo: UIImage?
    let shareUrl: String
    let hints: [VehicleSearchHint]
}

struct VehicleSearchOverview {
    var mine: VehicleSearchSummary? = nil
    var nearby: [VehicleSearchSummary] = []
    var reported: [VehicleSearchSummary] = []
}

struct VehicleSearchDraft {
    var category: VehicleCategory = .simson
    var stolen = true
    var title = ""
    var details = ""
    var place = ""
    var lastSeenAt = Date()
    var frameNumber = ""
    var policeReference = ""
}

private extension Date {
    init(millis value: Any?) { self.init(timeIntervalSince1970: ((value as? NSNumber)?.doubleValue ?? 0) / 1000) }
}

final class VehicleSearchRepository {
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    private func call(_ name: String, _ data: [String: Any]) async throws -> [String: Any] {
        let result = try await functions.httpsCallable(name).call(data)
        return result.data as? [String: Any] ?? [:]
    }

    private static func position(_ latitude: Double, _ longitude: Double) -> [String: Any] {
        ["latitude": latitude, "longitude": longitude]
    }

    func overview(latitude: Double?, longitude: Double?) async throws -> VehicleSearchOverview {
        var data: [String: Any] = [:]
        if let latitude, let longitude { data["location"] = Self.position(latitude, longitude) }
        let result = try await call("getVehicleSearches", data)
        func rows(_ key: String) -> [VehicleSearchSummary] {
            (result[key] as? [[String: Any]] ?? []).compactMap(VehicleSearchSummary.init)
        }
        return VehicleSearchOverview(
            mine: (result["mine"] as? [String: Any]).flatMap(VehicleSearchSummary.init),
            nearby: rows("nearby"),
            reported: rows("reported")
        )
    }

    /// Gibt die ID der neuen Suche zurück.
    func create(_ draft: VehicleSearchDraft, jpeg: Data, latitude: Double, longitude: Double) async throws -> String {
        let result = try await call("createVehicleSearch", [
            "category": draft.category.serverValue,
            "stolen": draft.stolen,
            "title": draft.title,
            "details": draft.details,
            "place": draft.place,
            "lastSeenAt": Int64(draft.lastSeenAt.timeIntervalSince1970 * 1000),
            "frameNumber": draft.frameNumber,
            "policeReference": draft.policeReference,
            "location": Self.position(latitude, longitude),
            "imageBase64": jpeg.base64EncodedString()
        ])
        return result["id"] as? String ?? ""
    }

    func detail(_ id: String) async throws -> VehicleSearchDetail {
        let row = try await call("getVehicleSearch", ["id": id])
        guard let summary = VehicleSearchSummary(row) else {
            throw NSError(domain: "VehicleSearch", code: 1, userInfo: [NSLocalizedDescriptionKey:
                featureText("Diese Suche ist nicht verfügbar.", "This search is not available.")])
        }
        let hints = (row["hints"] as? [[String: Any]] ?? []).compactMap { hint -> VehicleSearchHint? in
            guard let hintId = hint["id"] as? String, let text = hint["text"] as? String else { return nil }
            return VehicleSearchHint(id: hintId, text: text, senderName: hint["senderName"] as? String, createdAt: Date(millis: hint["createdAt"]))
        }
        return VehicleSearchDetail(
            summary: summary,
            details: row["details"] as? String ?? "",
            frameLast4: row["frameLast4"] as? String ?? "",
            policeReported: row["policeReported"] as? Bool ?? false,
            policeReference: row["policeReference"] as? String ?? "",
            mine: row["mine"] as? Bool ?? false,
            hidden: (row["status"] as? String) == "hidden",
            contactAllowed: row["contactAllowed"] as? Bool ?? false,
            photo: (row["photo"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) },
            shareUrl: row["shareUrl"] as? String ?? "",
            hints: hints
        )
    }

    func end(_ id: String) async throws { _ = try await call("endVehicleSearch", ["id": id]) }
    func sendHint(_ id: String, text: String) async throws { _ = try await call("sendVehicleSearchHint", ["id": id, "text": text]) }
    func deleteHint(_ id: String, hintId: String) async throws { _ = try await call("deleteVehicleSearchHint", ["id": id, "hintId": hintId]) }
    func report(_ id: String) async throws { _ = try await call("reportVehicleSearch", ["id": id]) }
    func moderate(_ id: String, remove: Bool) async throws {
        _ = try await call("moderateVehicleSearch", ["id": id, "action": remove ? "remove" : "restore"])
    }
}
