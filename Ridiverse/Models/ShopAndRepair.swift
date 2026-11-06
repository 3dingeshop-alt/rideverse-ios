import Foundation
import FirebaseFirestore

/// Firestore-Dokument: shopItems/{id} – kuratierter Shop-Eintrag (Partner-/Affiliate-Link).
struct ShopItem: Identifiable, Equatable {
    var id: String
    var vehicleCategory: VehicleCategory?
    var title: String
    var category: String
    var description: String
    var imageUrl: String?
    var priceLabel: String
    var affiliateUrl: String
    var curated: Bool
    var compatibleModels: [String]

    init(id: String, data: [String: Any]) {
        self.id = id
        self.vehicleCategory = VehicleCategory(rawValue: data.string("vehicleCategory"))
        self.title = data.string("title")
        self.category = data.string("category")
        self.description = data.string("description")
        self.imageUrl = data.str("imageUrl")
        self.priceLabel = data.string("priceLabel")
        self.affiliateUrl = data.string("affiliateUrl")
        self.curated = (data["curated"] as? Bool) ?? true
        self.compatibleModels = data.strings("compatibleModels")
    }
}

enum RepairDifficulty: String {
    case easy = "EASY"
    case medium = "MEDIUM"
    case hard = "HARD"

    var germanLabel: String {
        switch self {
        case .easy: return "Einfach"
        case .medium: return "Mittel"
        case .hard: return "Schwer"
        }
    }
}

/// Firestore-Dokument: repairEntries/{id} – Fehlercode-/Reparaturdatenbank.
struct RepairEntry: Identifiable, Equatable {
    var id: String
    var vehicleCategory: VehicleCategory
    var brand: String
    var model: String
    var errorCode: String
    var title: String
    var description: String
    var solutionSteps: [String]
    var difficulty: RepairDifficulty
    var communityVerified: Bool
    var imageUrl: String?
    var sourceUrl: String?
    var checkedAtEpochMillis:Int64 = 0
    var lookupPending: Bool
    var lookupRequestId: String?

    init(id: String, data: [String: Any]) {
        self.id = id
        self.vehicleCategory = VehicleCategory(rawValue: data.string("vehicleCategory")) ?? .eScooter
        self.brand = data.string("brand")
        self.model = data.string("model")
        self.errorCode = data.string("errorCode")
        self.title = data.string("title")
        self.description = data.string("description")
        self.solutionSteps = data.strings("solutionSteps")
        self.difficulty = RepairDifficulty(rawValue: data.string("difficulty")) ?? .easy
        self.communityVerified = data.bool("communityVerified")
        self.imageUrl = data.str("imageUrl")
        self.sourceUrl = data.str("sourceUrl")
        self.checkedAtEpochMillis = max(data.int64("lastVerifiedAtEpochMillis"),data.int64("researchedAtEpochMillis"))
        if let stamp=data["researchedAt"] as? Timestamp {self.checkedAtEpochMillis=max(self.checkedAtEpochMillis,Int64(stamp.dateValue().timeIntervalSince1970*1000))}
        self.lookupPending = data.bool("lookupPending")
        self.lookupRequestId = self.lookupPending ? self.id : nil
    }
}
