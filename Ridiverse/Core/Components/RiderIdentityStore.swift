import Foundation
import FirebaseFirestore

/// Aktueller Name und Abzeichen eines Kontos.
struct RiderIdentity: Equatable {
    var name: String?
    var handle: String?
    var verified = false
    var og = false
    var greenUntil: Double = 0
    /// Partner Weserblech: eigenes Zeichen an der Stelle des gelben Hakens.
    var weserblech = false
    /// Konto des Partners. Nutzernamen sind eindeutig und nur vom Server beschreibbar.
    static let weserblechUsername = "dasweserblech"
}

/// Ein Beobachter je Konto für die ganze App. Vorher öffnete jede Namenszeile (Kommentare, Feed, Listen) einen eigenen.
/// Nach dem Verschwinden bleibt der Beobachter kurz bestehen, damit Scrollen ihn nicht ständig neu aufbaut.
@MainActor final class RiderIdentityStore {
    static let shared = RiderIdentityStore()
    private static let linger: UInt64 = 20_000_000_000
    private static let maxRemembered = 400

    private struct Entry {
        var listener: ListenerRegistration?
        var watchers: [UUID: AsyncStream<RiderIdentity>.Continuation] = [:]
        var closing: Task<Void, Never>?
    }
    private var entries: [String: Entry] = [:]
    private var known: [String: RiderIdentity] = [:]

    /// Zuletzt bekannter Stand, damit der Name ohne Wechsel erscheint.
    func known(_ uid: String) -> RiderIdentity? { known[uid] }

    func updates(_ uid: String) -> AsyncStream<RiderIdentity> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            open(uid, id, continuation)
            continuation.onTermination = { _ in
                Task { @MainActor in RiderIdentityStore.shared.close(uid, id) }
            }
        }
    }

    private func open(_ uid: String, _ id: UUID, _ continuation: AsyncStream<RiderIdentity>.Continuation) {
        var entry = entries[uid] ?? Entry()
        entry.closing?.cancel()
        entry.closing = nil
        entry.watchers[id] = continuation
        if entry.listener == nil {
            entry.listener = Firestore.firestore().collection("users").document(uid).addSnapshotListener { document, error in
                guard error == nil, let document else { return }
                let identity = Self.identity(document.data())
                Task { @MainActor in RiderIdentityStore.shared.publish(uid, identity) }
            }
        }
        entries[uid] = entry
        if let current = known[uid] { continuation.yield(current) }
    }

    private func close(_ uid: String, _ id: UUID) {
        guard var entry = entries[uid] else { return }
        entry.watchers[id] = nil
        if entry.watchers.isEmpty {
            entry.closing?.cancel()
            entry.closing = Task { @MainActor in
                try? await Task.sleep(nanoseconds: Self.linger)
                guard !Task.isCancelled else { return }
                RiderIdentityStore.shared.remove(uid)
            }
        }
        entries[uid] = entry
    }

    private func remove(_ uid: String) {
        guard let entry = entries[uid], entry.watchers.isEmpty else { return }
        entry.listener?.remove()
        entries[uid] = nil
    }

    private func publish(_ uid: String, _ identity: RiderIdentity) {
        guard let entry = entries[uid] else { return }
        if known[uid] == nil, known.count >= Self.maxRemembered { known = known.filter { entries[$0.key] != nil } }
        guard known[uid] != identity else { return }
        known[uid] = identity
        entry.watchers.values.forEach { $0.yield(identity) }
    }

    nonisolated private static func identity(_ data: [String: Any]?) -> RiderIdentity {
        func text(_ key: String) -> String? {
            guard let value = data?[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }
        let badges = data?["profileBadges"] as? [[String: Any]] ?? []
        // Nur ein Admin kann Abzeichen vergeben (Server), deshalb ist der Abzeichenname hier verlässlich.
        let weserblech = text("username")?.lowercased() == RiderIdentity.weserblechUsername || badges.contains { ($0["name"] as? String ?? "").localizedCaseInsensitiveContains("weserblech") }
        return RiderIdentity(name: text("displayName") ?? text("username"), handle: text("username"),
                             verified: data?["isVerified"] as? Bool == true, og: data?["isOg"] as? Bool == true,
                             greenUntil: (data?["greenBadgeUntilEpochMillis"] as? NSNumber)?.doubleValue ?? 0,
                             weserblech: weserblech)
    }
}
