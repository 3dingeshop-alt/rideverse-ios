import Foundation
import FirebaseAuth
import FirebaseFunctions

/// Maschinenlesbarer Fehler eines Callables (`details.reason`, `details.limit`, `details.plus`, siehe
/// release-artifacts/V2-Umbau-Vertrag-Gruppen-Plus.md). Die Texte des Servers werden nie angezeigt, nur `reason` zählt.
struct CallableFailure: Error {
    let reason: String
    let limit: Int?
    let plus: Bool?

    init(_ error: Error) {
        let nsError = error as NSError
        let details = nsError.userInfo[FunctionsErrorDetailsKey] as? [String: Any] ?? [:]
        reason = (details["reason"] as? String) ?? ""
        limit = (details["limit"] as? NSNumber)?.intValue
        plus = (details["plus"] as? NSNumber)?.boolValue
    }
}

/// Ein Zahlen-Gate des Servers (Wert ohne Plus / mit Plus).
struct PlusIntGate: Equatable {
    let free: Int
    let plus: Int
    func value(isPlus: Bool) -> Int { isPlus ? plus : free }
}

/// Ein Ja/Nein-Gate des Servers.
struct PlusBoolGate: Equatable {
    let free: Bool
    let plus: Bool
}

/// Antwort von `getPlusGates`. Der Client zeigt nur an; die Durchsetzung liegt immer beim Server.
/// Fehlende Schlüssel bleiben `nil` (der Client nimmt keine Standardzahlen an).
struct PlusGates: Equatable {
    let isPlus: Bool
    let groupMaxMembers: PlusIntGate?
    let groupVoice: PlusBoolGate?
    let storiesPerDay: PlusIntGate?

    /// Gruppengröße, die für MICH als Ersteller gälte (nicht die einer fremden Gruppe).
    var ownGroupLimit: Int? { groupMaxMembers?.value(isPlus: isPlus) }

    init(isPlus: Bool, groupMaxMembers: PlusIntGate?, groupVoice: PlusBoolGate?, storiesPerDay: PlusIntGate?) {
        self.isPlus = isPlus
        self.groupMaxMembers = groupMaxMembers
        self.groupVoice = groupVoice
        self.storiesPerDay = storiesPerDay
    }

    init(data: [String: Any]) {
        let gates = data["gates"] as? [String: Any] ?? [:]
        self.init(
            isPlus: data["isPlus"] as? Bool ?? false,
            groupMaxMembers: Self.intGate(gates["groupMaxMembers"]),
            groupVoice: Self.boolGate(gates["groupVoice"]),
            storiesPerDay: Self.intGate(gates["storiesPerDay"])
        )
    }

    private static func intGate(_ raw: Any?) -> PlusIntGate? {
        guard let map = raw as? [String: Any],
              let free = (map["free"] as? NSNumber)?.intValue,
              let plus = (map["plus"] as? NSNumber)?.intValue else { return nil }
        return PlusIntGate(free: free, plus: plus)
    }

    private static func boolGate(_ raw: Any?) -> PlusBoolGate? {
        guard let map = raw as? [String: Any],
              let free = (map["free"] as? NSNumber)?.boolValue,
              let plus = (map["plus"] as? NSNumber)?.boolValue else { return nil }
        return PlusBoolGate(free: free, plus: plus)
    }
}

/// Holt die Plus-Gates (Callable `getPlusGates`). Kurz gecacht (5 Minuten, je Konto), kein Listener.
actor PlusGatesRepository {
    static let shared = PlusGatesRepository()

    private static let cacheSeconds: TimeInterval = 300
    private var cached: (uid: String, at: Date, gates: PlusGates)?
    private var inflight: (uid: String, task: Task<PlusGates, Error>)?

    /// `forceRefresh` umgeht den Cache (z. B. nach einem GROUP_LIMIT-Fehler).
    func gates(forceRefresh: Bool = false) async throws -> PlusGates {
        guard let uid = Auth.auth().currentUser?.uid else { throw ChatGroupError.notSignedIn }
        if !forceRefresh, let cached, cached.uid == uid, Date().timeIntervalSince(cached.at) < Self.cacheSeconds {
            return cached.gates
        }
        if let inflight, inflight.uid == uid { return try await inflight.task.value }

        let task = Task<PlusGates, Error> { try await Self.fetch() }
        inflight = (uid, task)
        do {
            let result = try await task.value
            cached = (uid, Date(), result)
            inflight = nil
            return result
        } catch {
            inflight = nil
            throw error
        }
    }

    /// Letzter bekannter Stand ohne Netzwerk (nil, wenn noch nie geladen oder anderes Konto).
    func cachedGates() -> PlusGates? {
        guard let uid = Auth.auth().currentUser?.uid, let cached, cached.uid == uid else { return nil }
        return cached.gates
    }

    private static func fetch() async throws -> PlusGates {
        let empty: [String: Any] = [:]
        let result = try await Functions.functions(region: "europe-west3").httpsCallable("getPlusGates").call(empty)
        guard let data = result.data as? [String: Any] else { throw ChatGroupError.profileMissing }
        return PlusGates(data: data)
    }
}
