import SwiftUI
import FirebaseFirestore

@MainActor
final class RepairViewModel: ObservableObject {
    /// Alle geladenen Einträge; Suche und Filter laufen darauf direkt auf dem Gerät.
    @Published private var all: [RepairEntry] = []
    var entries: [RepairEntry] { RepairRepository.filter(all, query: query, vehicleCategory: vehicleFilter) }
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var query = ""
    @Published var vehicleFilter: VehicleCategory?

    // Fehlercode-Suche
    @Published var lookupCategory: VehicleCategory = .eScooter
    @Published var lookupBrand = ""
    @Published var lookupModel = ""
    @Published var lookupCode = ""
    // Problem beschreiben: kurze Grundantwort der KI, auch kostenlos (Tageslimit und Zwischenspeicher liegen auf dem Server).
    @Published var problemText = ""
    @Published var hint: AiHint?
    @Published var hintError: String?
    @Published var hintLoading = false
    @Published var hintNeedsAd = false
    func askProblemHint(adUser: User? = nil) async {
        let text = problemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 8, !hintLoading else { return }
        hintLoading = true; hintError = nil; hint = nil; hintNeedsAd = false
        defer { hintLoading = false }
        do {
            let lang = Locale.current.language.languageCode?.identifier == "de" ? "de" : "en"
            let ask = { (nonce: String?) async throws -> AiHint in
                try await AiRepository.shared.problemHint(category: self.lookupCategory.rawValue, brand: self.lookupBrand.trimmingCharacters(in: .whitespacesAndNewlines), model: self.lookupModel.trimmingCharacters(in: .whitespacesAndNewlines), text: text, lang: lang, adNonce: nonce)
            }
            if let adUser { hint = try await AiExtraByAd.run(user: adUser) { try await ask($0) } } else { hint = try await ask(nil) }
        } catch {
            hintError = error.aiMessage
            hintNeedsAd = (error as? AiApiError)?.reason == "DAILY"
        }
    }
    @Published var isLookingUp = false
    @Published var lookupResult: RepairEntry?
    @Published var lookupError: String?
    @Published var lookupStatus: String?

    struct RecentLookup:Codable,Identifiable {
        let category:String,brand:String,model:String,code:String
        var id:String {[category,brand,model,code].joined(separator:"|").lowercased()}
    }
    @Published var recent:[RecentLookup]=[]
    private var historyOwner:String?
    private func rememberLookup() {
        guard let uid=historyOwner else{return}
        let item=RecentLookup(category:lookupCategory.rawValue,brand:lookupBrand.trimmingCharacters(in:.whitespacesAndNewlines),model:lookupModel.trimmingCharacters(in:.whitespacesAndNewlines),code:lookupCode.trimmingCharacters(in:.whitespacesAndNewlines))
        recent=Array(([item]+recent.filter {$0.id != item.id}).prefix(10))
        if let data=try? JSONEncoder().encode(recent) {UserDefaults.standard.set(data,forKey:"repair-history-"+uid)}
    }
    func repeatLookup(_ item:RecentLookup) async {lookupCategory=VehicleCategory(rawValue:item.category) ?? .eScooter;lookupBrand=item.brand;lookupModel=item.model;lookupCode=item.code;await lookup()}
    func clearRecent() {if let uid=historyOwner {UserDefaults.standard.removeObject(forKey:"repair-history-"+uid)};recent=[]}
    var matchingRecent:[RecentLookup] {recent.filter {$0.category==lookupCategory.rawValue && (lookupBrand.isEmpty || $0.brand.caseInsensitiveCompare(lookupBrand) == .orderedSame) && (lookupModel.isEmpty || $0.model.caseInsensitiveCompare(lookupModel) == .orderedSame)}}
    private let repo = RepairRepository()
    private let garage = GarageRepository()
    private var lookupListener: ListenerRegistration?
    private var handledLookupRequests = Set<String>()
    private var lookupGeneration = 0

    func prefill(user: User) async {
        historyOwner=user.uid
        recent=UserDefaults.standard.data(forKey:"repair-history-"+user.uid).flatMap {try? JSONDecoder().decode([RecentLookup].self,from:$0)} ?? []
        // Zuerst der Stand vom Gerät (sofort); nur ohne ihn auf den Server warten.
        var vehicles = await garage.cachedScooters(ownerUid: user.uid)
        if vehicles.isEmpty { vehicles = (try? await garage.getScooters(ownerUid: user.uid)) ?? [] }
        if let selected = vehicles.first(where: { $0.isSelected }) ?? vehicles.first {
            if lookupBrand != selected.brand || lookupModel != selected.model || lookupCategory != selected.vehicleCategory {
                lookupGeneration += 1; lookupListener?.remove(); lookupListener = nil
                lookupCode = ""; lookupResult = nil; lookupStatus = nil; isLookingUp = false
            }
            lookupCategory = selected.vehicleCategory
            lookupBrand = selected.brand
            lookupModel = selected.model
            vehicleFilter = selected.vehicleCategory
        } else {
            lookupGeneration += 1; lookupListener?.remove(); lookupListener = nil
            lookupBrand = ""; lookupModel = ""; lookupResult = nil; lookupStatus = nil; isLookingUp = false
            if let first = user.vehicleCategories.first { lookupCategory = first; vehicleFilter = first }
        }
    }

    func load() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        if all.isEmpty { all = (try? await repo.entries(cached: true)) ?? [] }
        do {
            all = try await repo.entries(cached: false)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func lookup() async {
        let brand = lookupBrand.trimmingCharacters(in: .whitespaces)
        let model = lookupModel.trimmingCharacters(in: .whitespaces)
        let code = lookupCode.trimmingCharacters(in: .whitespaces)
        guard !brand.isEmpty, !model.isEmpty, !code.isEmpty else { return }
        rememberLookup()
        lookupGeneration += 1
        let generation = lookupGeneration
        isLookingUp = true
        lookupError = nil
        lookupResult = nil
        lookupStatus = nil
        lookupListener?.remove()
        lookupListener = nil
        do {
            let entry = try await repo.lookupErrorCode(vehicleCategory: lookupCategory, brand: brand, model: model, errorCode: code)
            guard generation == lookupGeneration else { return }
            guard entry.lookupPending, let requestId = entry.lookupRequestId else {
                lookupResult = entry
                isLookingUp = false
                return
            }
            lookupStatus = NSLocalizedString("Deine Suche ist vorgemerkt. Unser Recherche-Assistent prüft den Fehlercode anhand verlässlicher Quellen. Das kann ein paar Minuten dauern. Sobald ein geprüfter Treffer bereitsteht, findest du ihn hier.", comment: "")
            lookupListener = repo.observeLookupRequest(id: requestId) { [weak self] data in
                Task { @MainActor in
                    guard let self, self.lookupGeneration == generation else { return }
                    let status = data.string("status")
                    if status == "complete" {
                        guard !self.handledLookupRequests.contains(requestId) else { return }
                        self.handledLookupRequests.insert(requestId)
                        self.lookupListener?.remove()
                        self.lookupListener = nil
                        let entryId = data.string("resultEntryId")
                        Task {
                            do {
                                guard let result = try await self.repo.getRepairEntry(id: entryId), !result.title.isEmpty else {
                                    throw RepairRepositoryError.invalidResponse
                                }
                                guard self.lookupGeneration == generation else { return }
                                self.lookupResult = result
                                if !self.all.contains(where: { $0.id == result.id }) {
                                    self.all.insert(result, at: 0)
                                }
                                self.lookupStatus = nil
                            } catch {
                                guard self.lookupGeneration == generation else { return }
                                self.lookupError = error.localizedDescription
                                self.lookupStatus = nil
                            }
                            self.isLookingUp = false
                        }
                    } else if status == "not_found" || status == "failed" {
                        self.lookupListener?.remove()
                        self.lookupListener = nil
                        self.isLookingUp = false
                        self.lookupStatus = nil
                        self.lookupError = status == "not_found"
                            ? NSLocalizedString("Die KI hat keinen ausreichend belegten Treffer gefunden und nichts gespeichert.", comment: "")
                            : (data.string("lastError").isEmpty ? NSLocalizedString("Die Recherche ist fehlgeschlagen. Bitte später erneut versuchen.", comment: "") : data.string("lastError"))
                    }
                }
            }
        } catch {
            guard lookupGeneration == generation else { return }
            lookupError = error.localizedDescription
            isLookingUp = false
        }
    }
}
