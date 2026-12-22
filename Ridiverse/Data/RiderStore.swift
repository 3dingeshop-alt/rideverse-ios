import Foundation
import FirebaseFunctions

enum RiderShare { case badges, goal, records }

/// Level und Profil-Freigaben. Alles entscheidet der Server (`functions/rider-level.js`); solange er die Funktionen noch nicht kennt
/// oder kein Netz da ist, bleibt `own` leer und die Oberfläche zeigt einfach nichts. Eigene Änderungen erscheinen sofort und werden
/// bei einem Fehler zurückgenommen.
@MainActor
final class RiderStore: ObservableObject {
    static let shared = RiderStore()
    /// Fahrten für das Level zählen: freiwillig, standardmäßig aus.
    static let countRidesKey = "rideverse.level.countRides"
    private static let claimedRideKey = "rideverse.level.claimedRide."
    private static let sentRidesKey = "rideverse.level.sentRides."
    private static let seenLevelKey = "rideverse.level.seen."

    @Published private(set) var profiles: [String: RiderProfile] = [:]
    @Published private var ownState: RiderOwn?
    @Published var message: String?
    /// Fahrzeug, dessen Freigabe gerade gespeichert wird.
    @Published private(set) var savingVehicle: String?

    private let functions = Functions.functions(region: "europe-west3")
    private var ownUid: String?
    private var loadedAt: [String: Date] = [:]
    private var loading = Set<String>()
    /// Der Server kennt die Funktionen noch nicht: bis zum nächsten App-Start nicht weiter anfragen.
    private var serverMissing = false
    private var changes = 0
    private var lastSave: Task<Void, Never>?

    func own(_ uid: String?) -> RiderOwn? { uid != nil && uid == ownUid ? ownState : nil }
    func profile(_ uid: String) -> RiderProfile? { profiles[uid] }
    func isPublic(_ vehicleId: String) -> Bool { ownState?.publicVehicleIds.contains(vehicleId) ?? false }

    // MARK: Laden

    /// Eigener Stand, höchstens einmal je Minute. Zählt vorher auf Wunsch die heutige Fahrt und gleicht freigegebene Zahlen ab.
    func loadOwn(uid: String, force: Bool = false) async {
        if ownUid != uid { ownUid = uid; ownState = nil }
        await claimRide(uid: uid)
        await load(uid: uid, own: true, maxAge: force ? 0 : 60)
        await sendRidesIfChanged(uid: uid)
    }

    /// Fremdes Profil, fünf Minuten zwischengespeichert.
    func loadProfile(uid: String) async { await load(uid: uid, own: false, maxAge: 300) }

    private func load(uid: String, own wantsOwn: Bool, maxAge: TimeInterval) async {
        let isOwn = wantsOwn || uid == ownUid
        guard !serverMissing, !uid.isEmpty, !loading.contains(uid) else { return }
        if let last = loadedAt[uid], Date().timeIntervalSince(last) < maxAge, !isOwn || ownState != nil { return }
        loading.insert(uid)
        defer { loading.remove(uid) }
        let before = changes
        guard let data = try? await call("getRiderProfile", ["uid": uid]) else { return }
        // Inzwischen etwas umgestellt: Die ältere Antwort darf das nicht überschreiben.
        guard !isOwn || before == changes else { return }
        loadedAt[uid] = Date()
        let row = data.featureRecord("profile")
        let showLevel = row["showLevel"] as? Bool ?? true
        profiles[uid] = row.isEmpty ? nil : RiderProfile(data: row)
        if ownUid == uid { ownState = RiderOwn(data: data.featureRecord("own"), showLevel: showLevel) }
    }

    @discardableResult
    private func call(_ name: String, _ data: [String: Any]) async throws -> [String: Any] {
        guard !serverMissing else { throw URLError(.unsupportedURL) }
        do {
            return try await functions.httpsCallable(name).call(data).data as? [String: Any] ?? [:]
        } catch {
            let failure = error as NSError
            // `getRiderProfile` antwortet selbst nie mit „nicht gefunden“: Dieser Fehler heißt, dass es die Funktion noch nicht gibt.
            if name == "getRiderProfile", failure.domain == FunctionsErrorDomain, failure.code == FunctionsErrorCode.notFound.rawValue { serverMissing = true }
            throw error
        }
    }

    // MARK: Level

    /// Seit dem letzten Öffnen der Level-Seite aufgestiegen?
    func hasNewLevel(uid: String) -> Bool {
        guard let mine = self.own(uid) else { return false }
        return mine.level > max(1, UserDefaults.standard.integer(forKey: Self.seenLevelKey + uid))
    }

    func markLevelSeen(uid: String) {
        guard let mine = self.own(uid), hasNewLevel(uid: uid) else { return }
        UserDefaults.standard.set(mine.level, forKey: Self.seenLevelKey + uid)
        objectWillChange.send()
    }

    func choose(plate: RiderPlate) {
        guard let uid = ownUid, let own = ownState, own.isUnlocked(plate) else { return }
        update(uid, "setRiderStyle", ["plate": plate.rawValue], own: { _ in }, profile: { $0.plate = plate })
    }

    /// `nil` blendet den Titel aus.
    func choose(title: RiderTitle?) {
        guard let uid = ownUid, let own = ownState else { return }
        if let title, !own.isUnlocked(title) { return }
        update(uid, "setRiderStyle", ["title": title?.rawValue ?? ""], own: { _ in }, profile: { $0.title = title })
    }

    func setShowLevel(_ on: Bool) {
        guard let uid = ownUid, let level = ownState?.level else { return }
        update(uid, "setRiderStyle", ["showLevel": on], own: { $0.showLevel = on }, profile: { $0.level = on ? level : nil })
    }

    // MARK: Freigaben

    func setSharing(_ share: RiderShare, _ on: Bool) {
        guard let uid = ownUid else { return }
        let numbers = Self.rideNumbers()
        switch share {
        case .badges:
            update(uid, "setRiderSharing", ["badges": on ? (numbers.badges as Any) : (NSNull() as Any)], own: { $0.sharesBadges = on }, profile: { $0.badgeIds = on ? numbers.badges : [] })
        case .goal:
            update(uid, "setRiderSharing", ["goal": on ? (numbers.goal as Any) : (NSNull() as Any)], own: { $0.sharesGoal = on }, profile: {
                $0.goalKm = on ? numbers.goal["goalKm"] : nil
                $0.weekKm = on ? numbers.goal["weekKm"] : nil
            })
        case .records:
            update(uid, "setRiderSharing", ["records": on ? (numbers.records as Any) : (NSNull() as Any)], own: { $0.sharesRecords = on }, profile: {
                $0.longestKm = on ? (numbers.records["longestKm"] ?? 0) : 0
                $0.totalKm = on ? (numbers.records["totalKm"] ?? 0) : 0
                $0.bestStreak = on ? (numbers.records["bestStreak"] ?? 0) : 0
            })
        }
    }

    /// Fahrzeug öffentlich zeigen oder wieder privat stellen. Der Schalter springt sofort um.
    func setPublic(_ on: Bool, vehicleId: String) {
        guard let uid = ownUid, ownState != nil, savingVehicle == nil else { return }
        changes += 1
        savingVehicle = vehicleId
        if on { ownState?.publicVehicleIds.insert(vehicleId) } else { ownState?.publicVehicleIds.remove(vehicleId) }
        RVHaptic.light()
        Task {
            do {
                let result = try await call("setVehiclePublic", ["vehicleId": vehicleId, "isPublic": on])
                if on, ownUid == uid { message = Self.photoNotice(result.string("photo")) }
            } catch {
                if ownUid == uid {
                    if on { ownState?.publicVehicleIds.remove(vehicleId) } else { ownState?.publicVehicleIds.insert(vehicleId) }
                    message = Self.text(error)
                }
            }
            savingVehicle = nil
            changes += 1
            if ownUid == uid { await load(uid: uid, own: true, maxAge: 0) }
        }
    }

    /// Nach einem Fotowechsel in der Garage die öffentliche Kopie erneuern – nur wenn das Fahrzeug freigegeben ist.
    func refreshPublicPhoto(vehicleId: String) {
        if isPublic(vehicleId) { setPublic(true, vehicleId: vehicleId) }
    }

    private static func photoNotice(_ result: String) -> String? {
        switch result {
        case "PLATE": return featureText("Gezeigt ohne Foto: Darauf ist ein Kennzeichen lesbar.", "Shown without photo: a license plate is readable in it.")
        case "REJECTED": return featureText("Gezeigt ohne Foto: Dieses Bild ist öffentlich nicht erlaubt.", "Shown without photo: this image is not allowed in public.")
        case "UNCHECKED": return featureText("Gezeigt ohne Foto: Es konnte gerade nicht geprüft werden. Bitte später noch einmal einschalten.", "Shown without photo: it could not be checked right now. Please turn it on again later.")
        default: return nil
        }
    }

    // MARK: Hilfen

    /// Zeigt eine Änderung sofort und speichert sie der Reihe nach. Scheitert das Speichern, wird der Serverstand neu geladen.
    private func update(_ uid: String, _ name: String, _ data: [String: Any], own changeOwn: (inout RiderOwn) -> Void, profile changeProfile: (inout RiderProfile) -> Void) {
        guard var own = ownState else { return }
        let before = (own: own, profile: profiles[uid])
        changes += 1
        let mine = changes
        changeOwn(&own)
        ownState = own
        if var profile = profiles[uid] { changeProfile(&profile); profiles[uid] = profile }
        RVHaptic.light()
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            do {
                try await call(name, data)
            } catch {
                guard ownUid == uid else { return }
                message = Self.text(error)
                if mine == changes {
                    ownState = before.own
                    profiles[uid] = before.profile
                } else {
                    // Inzwischen kam weiteres dazu: Der Server weiß am besten, was gilt.
                    await load(uid: uid, own: true, maxAge: 0)
                }
            }
        }
    }

    private static func text(_ error: Error) -> String {
        (error as NSError).domain == FunctionsErrorDomain ? error.localizedDescription : featureText("Das hat nicht geklappt. Bitte prüfe deine Verbindung.", "That did not work. Please check your connection.")
    }

    /// Meldet dem Server nur „heute gefahren“, ohne Strecke, Tempo, Dauer oder Ort. Zählt Fahrten ab 1 km und 5 Minuten.
    private func claimRide(uid: String) async {
        guard UserDefaults.standard.bool(forKey: Self.countRidesKey), !serverMissing else { return }
        let key = Self.claimedRideKey + uid, today = RideProgress.dayKey(Date())
        guard UserDefaults.standard.string(forKey: key) != today else { return }
        let rode = RideLog.load().contains { RideProgress.dayKey($0.startedAt) == today && $0.distanceMeters >= 1000 && $0.durationSeconds >= 300 }
        guard rode, (try? await call("claimRideXp", [:])) != nil else { return }
        UserDefaults.standard.set(today, forKey: key)
        loadedAt[uid] = nil
    }

    /// Ganze Kilometer aus dem Fortschritt auf dem Gerät. Bewusst ohne Höchstgeschwindigkeit, Orte und Routen.
    private static func rideNumbers() -> (badges: [String], goal: [String: Int], records: [String: Int]) {
        let progress = RideProgressStore.sync()
        let saved = UserDefaults.standard.integer(forKey: RideProgressStore.goalKey)
        let goalKm = saved > 0 ? saved : RideProgressStore.defaultGoalKm
        return (
            badges: RideBadge.all(for: progress).filter { $0.isEarned }.map { $0.id },
            goal: ["goalKm": goalKm, "weekKm": Int(progress.weekMeters(containing: Date()) / 1000)],
            records: ["longestKm": Int(progress.longestMeters / 1000), "totalKm": Int(progress.totalMeters / 1000), "bestStreak": progress.bestStreak]
        )
    }

    /// Freigegebene Zahlen still aktualisieren, aber nur wenn sie sich seit dem letzten Senden geändert haben. Läuft in derselben
    /// Reihenfolge wie die Schalter: Eine gerade beendete Freigabe kann so nicht versehentlich wieder angehen.
    private func sendRidesIfChanged(uid: String) async {
        let previous = lastSave
        let task = Task {
            await previous?.value
            guard ownUid == uid, let mine = ownState, mine.sharesBadges || mine.sharesGoal || mine.sharesRecords else { return }
            let numbers = Self.rideNumbers()
            var data: [String: Any] = [:]
            var parts = [RideProgress.dayKey(RideProgress.weekStart(Date()))]
            if mine.sharesBadges {
                data["badges"] = numbers.badges
                parts.append(numbers.badges.joined(separator: ","))
            }
            if mine.sharesGoal {
                data["goal"] = numbers.goal
                parts.append(Self.signature(numbers.goal))
            }
            if mine.sharesRecords {
                data["records"] = numbers.records
                parts.append(Self.signature(numbers.records))
            }
            let signature = parts.joined(separator: "|"), key = Self.sentRidesKey + uid
            guard UserDefaults.standard.string(forKey: key) != signature else { return }
            guard (try? await call("setRiderSharing", data)) != nil else { return }
            UserDefaults.standard.set(signature, forKey: key)
        }
        lastSave = task
        await task.value
    }

    private static func signature(_ values: [String: Int]) -> String {
        values.keys.sorted().map { "\($0)=\(values[$0] ?? 0)" }.joined(separator: ",")
    }
}
