import Foundation
import FirebaseFirestore
import FirebaseFunctions
import FirebaseStorage
import FirebaseAuth

// MARK: - Garage

final class GarageRepository {
    private var db: Firestore { Firestore.firestore() }

    private func garage(_ ownerUid: String) -> CollectionReference {
        db.collection("users").document(ownerUid).collection("garage")
    }

    /// Lädt das Foto hoch und gibt die neue Adresse zurück.
    @discardableResult
    func updatePhoto(vehicleId: String, jpeg: Data) async throws -> String {
        guard let uid = Auth.auth().currentUser?.uid, jpeg.count <= 5 * 1024 * 1024,
              try await garage(uid).document(vehicleId).getDocument().exists else { throw URLError(.noPermissionsToReadFile) }
        let ref = Storage.storage().reference().child("garageImages/\(uid)/\(vehicleId).jpg")
        let metadata = StorageMetadata(); metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(jpeg, metadata: metadata)
        // V3: Die Datei liegt immer unter demselben Pfad. Ohne Versionsangabe kann der Bild-Cache das alte Foto weiter zeigen –
        // ein neues Bild wirkte dann wie „nicht hochgeladen“. Firebase ignoriert den Zusatz `v` (Spiegel zu Android).
        let base = try await ref.downloadURL().absoluteString
        let url = base + (base.contains("?") ? "&" : "?") + "v=\(Int64(Date().timeIntervalSince1970 * 1000))"
        try await garage(uid).document(vehicleId).updateData(["photoUrl": url])
        return url
    }

    func getScooters(ownerUid: String) async throws -> [ScooterProfile] {
        let docs = try await garage(ownerUid).getDocuments().documents
        return docs.map { ScooterProfile(id: $0.documentID, data: $0.data()) }
    }

    /// Zuletzt auf dem Gerät gespeicherter Stand, ohne Netz. Leer, wenn die Garage hier noch nie geladen wurde.
    func cachedScooters(ownerUid: String) async -> [ScooterProfile] {
        guard let docs = try? await garage(ownerUid).getDocuments(source: .cache).documents else { return [] }
        return docs.map { ScooterProfile(id: $0.documentID, data: $0.data()) }
    }

    /// Neue Fahrzeug-ID, die sofort (ohne Server) feststeht.
    func newScooterId(ownerUid: String) -> String { garage(ownerUid).document().documentID }

    /// Speichert ein neues Fahrzeug unter seiner bereits vergebenen ID.
    func addScooter(_ scooter: ScooterProfile) async throws {
        try await garage(scooter.ownerUid).document(scooter.id).setData(scooter.asFirestoreData)
    }

    /// Ändert nur den angezeigten Namen (Spitzname) eines eigenen Fahrzeugs; Marke/Modell bleiben.
    func renameScooter(ownerUid: String, scooterId: String, nickname: String) async throws {
        try await garage(ownerUid).document(scooterId).updateData(["nickname": String(nickname.prefix(40))])
    }

    /// Löscht ein Fahrzeug; `nextSelectedId` wird im selben Schritt das neue aktive Fahrzeug.
    func deleteScooter(ownerUid: String, scooterId: String, nextSelectedId: String?) async throws {
        let batch = db.batch()
        batch.deleteDocument(garage(ownerUid).document(scooterId))
        if let nextSelectedId { batch.updateData(["isSelected": true], forDocument: garage(ownerUid).document(nextSelectedId)) }
        try await batch.commit()
    }

    /// Setzt das aktive Fahrzeug. `among` sind die bekannten Fahrzeuge; ohne vorheriges Lesen bleiben schnelle Wechsel in der
    /// Reihenfolge, in der getippt wurde.
    func selectScooter(ownerUid: String, scooterId: String, among ids: [String]) async throws {
        let batch = db.batch()
        for id in ids { batch.updateData(["isSelected": id == scooterId], forDocument: garage(ownerUid).document(id)) }
        try await batch.commit()
    }
}

// MARK: - Modell-Katalog

final class ScooterModelRepository {
    private var db: Firestore { Firestore.firestore() }

    func getModels() async throws -> [ScooterModel] {
        let docs = try await db.collection("scooterModels").getDocuments().documents
        return docs
            .map { ScooterModel(id: $0.documentID, data: $0.data()) }
            .sorted { ($0.brand.lowercased(), $0.model.lowercased()) < ($1.brand.lowercased(), $1.model.lowercased()) }
    }
}

// MARK: - Shop

final class ShopRepository {
    private var db: Firestore { Firestore.firestore() }

    func getItems(category: String?, forModel: String?, vehicleCategory: VehicleCategory?) async throws -> [ShopItem] {
        var query: Query = db.collection("shopItems")
        if let category, !category.isEmpty {
            query = query.whereField("category", isEqualTo: category)
        }
        let docs = try await query.getDocuments().documents
        let items = docs.map { ShopItem(id: $0.documentID, data: $0.data()) }
        // Filter clientseitig (wie auf Android): ältere, handkuratierte Einträge ohne Fahrzeug-Typ
        // bleiben für alle sichtbar.
        return items
            .filter { vehicleCategory == nil || $0.vehicleCategory == nil || vehicleCategory!.accepts($0.vehicleCategory!) }
            .filter { item in
                guard let forModel, !forModel.isEmpty else { return true }
                return item.curated || item.compatibleModels.contains { $0.caseInsensitiveCompare(forModel) == .orderedSame }
            }
    }
}

extension ShopRepository {
    /// Legt ein Produkt über die Cloud Function `addShopItem` an. Der Server erlaubt das nur
    /// Nutzern mit Verifizierungs-Häkchen, nicht allein durch Plus.
    func addItem(title: String, description: String, category: String, priceLabel: String,
                 affiliateUrl: String, imageUrl: String, vehicleCategory: VehicleCategory?) async throws {
        var payload: [String: Any] = [
            "title": title, "description": description, "category": category,
            "priceLabel": priceLabel, "affiliateUrl": affiliateUrl, "imageUrl": imageUrl,
        ]
        if let vehicleCategory { payload["vehicleCategory"] = vehicleCategory.wireValue }
        _ = try await Functions.functions(region: "europe-west3").httpsCallable("addShopItem").call(payload)
    }
}

// MARK: - Reparatur-Datenbank + Fehlercode-Suche

enum RepairRepositoryError: LocalizedError {
    case invalidResponse

    var errorDescription: String? { "Ungültige Antwort der Fehlercode-Suche." }
}

final class RepairRepository {
    private var db: Firestore { Firestore.firestore() }
    /// Gleiche Region wie die Cloud Functions (functions/index.js, REGION).
    private var functions: Functions { Functions.functions(region: "europe-west3") }

    /// Alle Einträge; `cached` liest nur vom Gerät (sofort, ohne Netz).
    func entries(cached: Bool) async throws -> [RepairEntry] {
        let docs = try await db.collection("repairEntries").getDocuments(source: cached ? .cache : .default).documents
        return docs.map { RepairEntry(id: $0.documentID, data: $0.data()) }
    }

    /// Filtert geladene Einträge auf dem Gerät – die Suche reagiert damit bei jedem Buchstaben sofort.
    static func filter(_ all: [RepairEntry], query: String, vehicleCategory: VehicleCategory?) -> [RepairEntry] {
        let entries = all.filter { entry in vehicleCategory.map { $0.accepts(entry.vehicleCategory) } ?? true }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle.isEmpty { return entries }
        return entries.filter {
            $0.errorCode.lowercased().contains(needle)
                || $0.model.lowercased().contains(needle)
                || $0.brand.lowercased().contains(needle)
                || $0.title.lowercased().contains(needle)
        }
    }

    /// Erst Firestore-Cache, bei Treffer-Miss die Cloud Function (Gemini + Bildersuche).
    func lookupErrorCode(vehicleCategory: VehicleCategory, brand: String, model: String, errorCode: String) async throws -> RepairEntry {
        let cached = try await db.collection("repairEntries")
            .whereField("vehicleCategory", isEqualTo: vehicleCategory.serverValue)
            .whereField("brand", isEqualTo: brand)
            .whereField("model", isEqualTo: model)
            .whereField("errorCode", isEqualTo: errorCode)
            .limit(to: 1)
            .getDocuments()
            .documents
            .first
        if let cached {
            // Direkt den vorhandenen Treffer zurückgeben; der Hintergrundaufruf zählt die
            // Nutzung und stößt nach zehn Aufrufen leise eine Quellenprüfung an.
            Task {
                _ = try? await functions.httpsCallable("trackRepairLookup").call([
                    "vehicleCategory": vehicleCategory.serverValue,
                    "brand": brand,
                    "model": model,
                    "errorCode": errorCode,
                ])
            }
            return RepairEntry(id: cached.documentID, data: cached.data())
        }

        let result = try await functions.httpsCallable("getRepairLookup").call([
            "vehicleCategory": vehicleCategory.serverValue,
            "brand": brand,
            "model": model,
            "errorCode": errorCode,
        ])
        guard let data = result.data as? [String: Any] else {
            throw RepairRepositoryError.invalidResponse
        }
        return RepairEntry(id: data.string("id"), data: data)
    }

    func observeLookupRequest(id: String, onUpdate: @escaping ([String: Any]) -> Void) -> ListenerRegistration {
        db.collection("repairLookupRequests").document(id).addSnapshotListener { snapshot, error in
            guard error == nil, let data = snapshot?.data() else { return }
            onUpdate(data)
        }
    }

    func getRepairEntry(id: String) async throws -> RepairEntry? {
        let snapshot = try await db.collection("repairEntries").document(id).getDocument()
        guard let data = snapshot.data() else { return nil }
        return RepairEntry(id: snapshot.documentID, data: data)
    }
}

// MARK: - Admin / Moderation

final class AdminRepository {
    private var db: Firestore { Firestore.firestore() }

    func searchUsers(usernamePrefix: String, limit: Int = 30) async throws -> [User] {
        let needle = usernamePrefix.lowercased()
        let query: Query
        if needle.isEmpty {
            query = db.collection("users").order(by: "username").limit(to: limit)
        } else {
            query = db.collection("users")
                .order(by: "usernameLower")
                .start(at: [needle])
                .end(at: [needle + "\u{f8ff}"])
                .limit(to: limit)
        }
        let docs = try await query.getDocuments().documents
        return docs.map { User(uid: $0.documentID, data: $0.data()) }
    }

    /// Vergibt/entzieht das Verifizierungs-Häkchen und zieht es auf alle Videos/Posts des Nutzers nach.
    func setVerified(uid: String, verified: Bool) async throws {
        try await db.collection("users").document(uid).updateData(["isVerified": verified])
        await fanOut(uid: uid, collection: "shorts", field: "authorIsVerified", value: verified)
        await fanOut(uid: uid, collection: "posts", field: "authorIsVerified", value: verified)
    }

    func setBanned(uid: String, banned: Bool) async throws {
        _ = try await Functions.functions(region:"europe-west3").httpsCallable("setAccountSuspension").call(["uid":uid,"banned":banned,"hours":0,"reason":"Durch die Moderation gesperrt."])
    }

    private func fanOut(uid: String, collection: String, field: String, value: Any) async {
        guard let docs = try? await db.collection(collection).whereField("authorUid", isEqualTo: uid).getDocuments().documents else { return }
        var index = 0
        while index < docs.count {
            let chunk = docs[index..<min(index + 400, docs.count)]
            let batch = db.batch()
            for doc in chunk { batch.updateData([field: value], forDocument: doc.reference) }
            try? await batch.commit()
            index += 400
        }
    }
}
