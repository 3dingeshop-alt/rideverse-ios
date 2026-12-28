import Foundation
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

/// Geräte & Sitzungen: Dieses Gerät meldet sich beim Start beim Server an. Wurde es in der Geräteliste abgemeldet, meldet es sich
/// beim nächsten Start selbst ab. Der Server führt die Liste (`functions/device-sessions.js`).
enum DeviceSessions {
    private static let idKey = "deviceSession.id.v1"
    static var deviceId: String {
        if let saved = UserDefaults.standard.string(forKey: idKey) { return saved }
        let created = UUID().uuidString
        UserDefaults.standard.set(created, forKey: idKey)
        return created
    }
    static var deviceName: String { "\(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)" }

    /// Meldet das Gerät an; `true`, wenn es abgemeldet wurde und der Nutzer ausgeloggt werden soll. Netzfehler gelten nicht als Abmeldung.
    static func register() async -> Bool {
        do {
            let result = try await Functions.functions(region: "europe-west3").httpsCallable("registerDeviceSession")
                .call(["deviceId": deviceId, "name": deviceName, "platform": "ios", "deviceKey": DeviceIdentity.key])
            return (result.data as? [String: Any])?["revoked"] as? Bool == true
        } catch { return false }
    }
}

struct DeviceSession: Identifiable, Hashable {
    let id: String
    let name: String
    let platform: String
    let lastActive: Date
    let revoked: Bool
    var isThisDevice: Bool { id == DeviceSessions.deviceId }
}

enum DeviceSessionRepository {
    static func load() async throws -> [DeviceSession] {
        guard let uid = Auth.auth().currentUser?.uid else { return [] }
        let docs = try await Firestore.firestore().collection("deviceSessions").whereField("uid", isEqualTo: uid).getDocuments().documents
        return docs.compactMap { doc -> DeviceSession? in
            let data = doc.data()
            guard let id = data["deviceId"] as? String else { return nil }
            let millis = (data["lastActiveAtEpochMillis"] as? NSNumber)?.doubleValue ?? 0
            return DeviceSession(id: id, name: data["name"] as? String ?? "?", platform: data["platform"] as? String ?? "ios",
                                 lastActive: Date(timeIntervalSince1970: millis / 1000), revoked: data["revoked"] as? Bool == true)
        }.sorted { $0.lastActive > $1.lastActive }
    }

    static func revoke(_ id: String) async throws {
        _ = try await Functions.functions(region: "europe-west3").httpsCallable("revokeDeviceSession").call(["deviceId": id])
    }
}
