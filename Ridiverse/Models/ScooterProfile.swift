import Foundation

/// Firestore-Dokument: users/{uid}/garage/{scooterId}
struct ScooterProfile: Identifiable, Equatable {
    var id: String = ""
    var ownerUid: String = ""
    var vehicleCategory: VehicleCategory = .eScooter
    var brand: String = ""
    var model: String = ""
    var nickname: String = ""
    var purchaseYear: Int? = nil
    var photoUrl: String? = nil
    var modifications: [String] = []
    var notes: String = ""
    var isSelected: Bool = false

    init(
        id: String = "",
        ownerUid: String = "",
        vehicleCategory: VehicleCategory = .eScooter,
        brand: String = "",
        model: String = "",
        nickname: String = "",
        isSelected: Bool = false
    ) {
        self.id = id
        self.ownerUid = ownerUid
        self.vehicleCategory = vehicleCategory
        self.brand = brand
        self.model = model
        self.nickname = nickname
        self.isSelected = isSelected
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        self.ownerUid = data.string("ownerUid")
        self.vehicleCategory = VehicleCategory.decode(data)
        self.brand = data.string("brand")
        self.model = data.string("model")
        self.nickname = data.string("nickname")
        self.purchaseYear = data.optInt("purchaseYear")
        self.photoUrl = data.str("photoUrl")
        self.modifications = data.strings("modifications")
        self.notes = data.string("notes")
        self.isSelected = data.bool("isSelected")
    }

    var asFirestoreData: [String: Any] {
        [
            "id": id,
            "ownerUid": ownerUid,
            "vehicleCategory": vehicleCategory.wireValue,
            "vehicleCategoryDetail": vehicleCategory == .car ? "CAR" : "",
            "brand": brand,
            "model": model,
            "nickname": nickname,
            "purchaseYear": purchaseYear ?? NSNull(),
            "photoUrl": photoUrl ?? NSNull(),
            "modifications": modifications,
            "notes": notes,
            "isSelected": isSelected,
        ]
    }
}

/// Firestore-Dokument: scooterModels/{id} – von der KI-Recherche befüllte Modell-Liste.
struct ScooterModel: Identifiable, Equatable {
    var id: String
    var vehicleCategory: VehicleCategory
    var brand: String
    var model: String

    init(id: String, data: [String: Any]) {
        self.id = id
        self.vehicleCategory = VehicleCategory(rawValue: data.string("vehicleCategory")) ?? .eScooter
        self.brand = data.string("brand")
        self.model = data.string("model")
    }
}
