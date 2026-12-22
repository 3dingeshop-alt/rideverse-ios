import SwiftUI

/// Zustand der Garage. Jede Aktion ändert die Anzeige sofort; der Server läuft im Hintergrund nach. Scheitert er, wird genau
/// diese eine Änderung zurückgenommen und eine Meldung gezeigt.
@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var scooters: [ScooterProfile] = [] { didSet { rememberActive() } }
    @Published private(set) var models: [ScooterModel] = []
    /// Nur wahr, solange es noch gar nichts anzuzeigen gibt.
    @Published private(set) var isLoading = true
    @Published private(set) var loadError: String?
    /// Gerade gewählte Fotos: sofort sichtbar, während sie noch hochgeladen werden.
    @Published private(set) var localPhotos: [String: UIImage] = [:]
    @Published private(set) var uploading: Set<String> = []
    @Published var toast: String?

    private let garage = GarageRepository()
    private let modelRepo = ScooterModelRepository()
    /// Zählt eigene Änderungen, damit eine ältere Server-Antwort sie nicht überschreibt.
    private var changes = 0
    private var pendingWrites = 0
    private var owner: String?

    var active: ScooterProfile? { scooters.first(where: { $0.isSelected }) ?? scooters.first }

    func load(uid: String) async {
        if owner != uid { owner = uid; scooters = []; localPhotos = [:]; isLoading = true }
        loadError = nil
        if scooters.isEmpty {
            let cached = await garage.cachedScooters(ownerUid: uid)
            if scooters.isEmpty, !cached.isEmpty { scooters = Self.sorted(cached); isLoading = false }
        }
        let before = changes
        do {
            let fresh = try await garage.getScooters(ownerUid: uid)
            if before == changes, pendingWrites == 0, owner == uid { scooters = Self.sorted(fresh) }
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
        if models.isEmpty { models = (try? await modelRepo.getModels()) ?? [] }
    }

    /// Legt das Fahrzeug an; ein gewähltes Foto lädt danach im Hintergrund hoch.
    func add(_ scooter: ScooterProfile, photo: Data?, care: CareSetup, uid: String) async {
        var item = scooter
        item.ownerUid = uid
        item.id = garage.newScooterId(ownerUid: uid)
        item.isSelected = scooters.isEmpty
        MaintenanceStore.start(care, for: item)
        withAnimation(RVMotion.settle) { scooters = Self.sorted(scooters + [item]) }
        RVHaptic.light()
        begin()
        do {
            try await garage.addScooter(item)
            end()
        } catch {
            end()
            withAnimation(RVMotion.settle) { scooters.removeAll { $0.id == item.id } }
            MaintenanceStore.remove(item.id)
            toast = featureText("Speichern fehlgeschlagen: ", "Saving failed: ") + error.localizedDescription
            return
        }
        if care.reminders, !(await MaintenanceStore.setReminders(true, for: item)) {
            toast = featureText("Für Erinnerungen bitte Mitteilungen in den iOS-Einstellungen erlauben.", "To get reminders, please allow notifications in iOS Settings.")
        }
        if let photo { await updatePhoto(id: item.id, data: photo) }
    }

    func rename(_ scooter: ScooterProfile, to nickname: String, uid: String) async {
        let name = String(nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard let old = scooters.first(where: { $0.id == scooter.id })?.nickname, old != name else { return }
        setNickname(name, id: scooter.id)
        begin()
        defer { end() }
        do {
            try await garage.renameScooter(ownerUid: uid, scooterId: scooter.id, nickname: name)
        } catch {
            if scooters.first(where: { $0.id == scooter.id })?.nickname == name { setNickname(old, id: scooter.id) }
            toast = featureText("Umbenennen fehlgeschlagen: ", "Renaming failed: ") + error.localizedDescription
        }
    }

    /// Verkleinert auf 1600 px (JPEG ohne Metadaten, ≤ 5 MB) wie Android `JpegImagePreparer`, zeigt das Bild sofort und lädt es hoch.
    func updatePhoto(id: String, data: Data) async {
        uploading.insert(id)
        begin()
        defer { uploading.remove(id); end() }
        let previous = localPhotos[id]
        do {
            // Abseits des Hauptthreads, damit die Oberfläche auch bei großen Fotos flüssig bleibt.
            let jpeg = try await Task.detached(priority: .userInitiated) { try RVImagePrep.jpeg(from: data) }.value
            if let image = UIImage(data: jpeg) { withAnimation(RVMotion.settle) { localPhotos[id] = image } }
            let url = try await garage.updatePhoto(vehicleId: id, jpeg: jpeg)
            if let index = scooters.firstIndex(where: { $0.id == id }) { scooters[index].photoUrl = url }
            // Öffentlich gezeigtes Fahrzeug: Die geprüfte Kopie im Profil soll zum neuen Foto passen.
            RiderStore.shared.refreshPublicPhoto(vehicleId: id)
        } catch {
            guard scooters.contains(where: { $0.id == id }) else { return } // inzwischen gelöscht
            withAnimation(RVMotion.settle) { localPhotos[id] = previous }
            toast = featureText("Das Foto wurde nicht gespeichert: ", "The photo was not saved: ") + error.localizedDescription
        }
    }

    func delete(_ scooter: ScooterProfile, uid: String) async {
        guard let removed = scooters.first(where: { $0.id == scooter.id }) else { return }
        withAnimation(RVMotion.settle) { scooters.removeAll { $0.id == removed.id } }
        var nextId: String?
        if removed.isSelected, let next = scooters.first { nextId = next.id; mark(selected: next.id) }
        begin()
        defer { end() }
        do {
            try await garage.deleteScooter(ownerUid: uid, scooterId: removed.id, nextSelectedId: nextId)
            localPhotos[removed.id] = nil
            MaintenanceStore.remove(removed.id)
        } catch {
            // Wieder aktiv nur, wenn inzwischen kein anderes Fahrzeug von Hand gewählt wurde.
            let selectedNow = scooters.first(where: { $0.isSelected })?.id
            var restored = removed
            restored.isSelected = removed.isSelected && selectedNow == nextId
            withAnimation(RVMotion.settle) {
                scooters = Self.sorted(scooters.filter { $0.id != removed.id } + [restored])
                if restored.isSelected { mark(selected: restored.id) }
            }
            toast = featureText("Löschen fehlgeschlagen: ", "Deleting failed: ") + error.localizedDescription
        }
    }

    func select(_ scooter: ScooterProfile, uid: String) async {
        let previous = scooters.first(where: { $0.isSelected })?.id
        guard previous != scooter.id else { return }
        withAnimation(RVMotion.settle) { mark(selected: scooter.id) }
        RVHaptic.light()
        begin()
        defer { end() }
        do {
            try await garage.selectScooter(ownerUid: uid, scooterId: scooter.id, among: scooters.map { $0.id })
        } catch {
            // Nur zurücknehmen, wenn inzwischen nichts anderes gewählt wurde.
            if let previous, scooters.first(where: { $0.isSelected })?.id == scooter.id { withAnimation(RVMotion.settle) { mark(selected: previous) } }
            toast = featureText("Auswahl fehlgeschlagen: ", "Selection failed: ") + error.localizedDescription
        }
    }

    // MARK: - Hilfen

    private func begin() { changes += 1; pendingWrites += 1 }
    private func end() { changes += 1; pendingWrites -= 1 }

    private func mark(selected id: String) {
        var updated = scooters
        for index in updated.indices { updated[index].isSelected = updated[index].id == id }
        scooters = updated
    }

    private func setNickname(_ name: String, id: String) {
        guard let index = scooters.firstIndex(where: { $0.id == id }) else { return }
        scooters[index].nickname = name
    }

    /// Merkt sich das aktive Fahrzeug für die Kilometerzählung neuer Fahrten.
    private func rememberActive() {
        guard let id = active?.id, id != RideProgressStore.activeVehicleId else { return }
        RideProgressStore.activeVehicleId = id
    }

    /// Gleiche Reihenfolge wie die Server-Antwort (nach ID), damit beim Nachladen nichts springt.
    private static func sorted(_ items: [ScooterProfile]) -> [ScooterProfile] { items.sorted { $0.id < $1.id } }
}

extension VehicleCategory {
    /// Symbol der Fahrzeugart. Neuere Symbole gibt es erst ab iOS 17; sonst greift das jeweils letzte der Liste.
    var symbolName: String {
        let choices: [String]
        switch self {
        case .eScooter: choices = ["scooter"]
        case .stuntScooter: choices = ["skateboard.fill", "figure.skating"]
        case .eBike: choices = ["bicycle"]
        case .eMotorcycle: choices = ["motorcycle.fill", "bolt.fill"]
        case .moped, .simson, .zuendapp, .hercules, .kreidler, .honda: choices = ["moped.fill", "gearshape.fill"]
        case .car: choices = ["car.fill"]
        case .other: choices = ["ellipsis.circle.fill"]
        }
        return choices.first { UIImage(systemName: $0) != nil } ?? "wrench.and.screwdriver"
    }
}
