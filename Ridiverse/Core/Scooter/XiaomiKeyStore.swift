import Foundation
import Security

/// Der Bluetooth-Schlüssel des Scooters bleibt auf diesem iPhone (Schlüsselbund, ohne iCloud).
/// Die PIN wird nicht gespeichert.
enum XiaomiKeyStore {
    private static var base: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "com.scootverse.app.xiaomi-scooter",
         kSecAttrAccount: "scooter-key"]
    }

    static func load() -> Data? {
        var query = base
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else { return nil }
        return data
    }

    @discardableResult
    static func save(_ key: Data) -> Bool {
        delete()
        var query = base
        query[kSecValueData] = key
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        SecItemDelete(base as CFDictionary)
    }
}
