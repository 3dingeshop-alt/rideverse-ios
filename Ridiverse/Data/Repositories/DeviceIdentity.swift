import Foundation
import Security

/// Zufällige Kennung dieses Geräts im Schlüsselbund. Sie übersteht das Neuinstallieren der App und wird nur
/// an den eigenen Server gesendet: höchstens ein neues Konto je Gerät und Woche, keine neuen Konten auf dem
/// Gerät eines gesperrten Kontos. Der Server speichert nur einen Hash.
enum DeviceIdentity {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "rideverse.device",
        kSecAttrAccount as String: "signup",
    ]

    static var key: String {
        var search = query
        search[kSecReturnData as String] = true
        var found: CFTypeRef?
        if SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess,
           let data = found as? Data, let value = String(data: data, encoding: .utf8) { return value }
        let value = UUID().uuidString
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
        return value
    }
}
