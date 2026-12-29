import Foundation
import CryptoKit
import Security
import FirebaseAuth
import FirebaseFunctions

/// V3: Ende-zu-Ende-Verschlüsselung für 1:1-Chats.
///
/// - Jedes Gerät erzeugt einmal ein Curve25519-Schlüsselpaar. Der private Schlüssel bleibt im Schlüsselbund dieses Geräts
///   (`ThisDeviceOnly`, kein iCloud-Abgleich); nur der öffentliche Schlüssel geht an den Server (`setChatPublicKey`).
/// - Beide Seiten leiten aus ihrem privaten und dem öffentlichen Schlüssel der anderen Person denselben Schlüssel ab
///   (X25519 + HKDF-SHA256) und verschlüsseln mit AES-GCM. Der Server sieht nur Chiffretext.
/// - Den öffentlichen Schlüssel der anderen Person gibt der Server nur heraus, wenn **beide Konten erwachsen** sind
///   (`getChatPublicKey`). Chats mit Minderjährigen bleiben unverschlüsselt und damit für den Jugendschutz prüfbar.
/// - Format im Feld `text`: `e2e1.<Schlüssel-ID Absender>.<Schlüssel-ID Empfänger>.<Base64 AES-GCM combined>`.
///   Ältere Apps und Android zeigen diesen Text roh; deshalb verschlüsselt die App nur, wenn die andere Person selbst
///   einen Schlüssel veröffentlicht hat (also eine V3-App nutzt).
/// - Neues Gerät = neuer Schlüssel: ältere verschlüsselte Nachrichten sind dort nicht lesbar (wie bei Messengern ohne Backup).
final class ChatE2E: @unchecked Sendable {
    static let shared = ChatE2E()
    static let prefix = "e2e1."
    /// Platz für Präfix, Schlüssel-IDs und GCM-Überhang innerhalb der 2000 Zeichen der Regel.
    static let maxPlaintextLength = 1400
    /// Gezählt werden Bytes, denn Umlaute und Emojis brauchen verschlüsselt mehr Platz als ein Zeichen.
    static func fits(_ text: String) -> Bool { text.utf8.count <= maxPlaintextLength }
    /// Teilt einen langen Text in verschlüsselbare Stücke, möglichst an Leerzeichen.
    static func parts(_ text: String) -> [String] {
        var parts: [String] = [], rest = Substring(text)
        while rest.utf8.count > maxPlaintextLength {
            var end = rest.startIndex, space: Substring.Index?, bytes = 0
            while end < rest.endIndex {
                let size = String(rest[end]).utf8.count
                if bytes + size > maxPlaintextLength { break }
                if rest[end].isWhitespace { space = end }
                bytes += size; end = rest.index(after: end)
            }
            // Ein einzelnes übergroßes Zeichen lässt sich nicht teilen.
            guard end > rest.startIndex else { break }
            let cut = space.map { $0 > rest.startIndex ? $0 : end } ?? end
            parts.append(String(rest[..<cut]))
            rest = rest[cut...].drop(while: { $0.isWhitespace })
        }
        if !rest.isEmpty { parts.append(String(rest)) }
        return parts
    }

    private let lock = NSLock()
    private var privateKeys: [String: Curve25519.KeyAgreement.PrivateKey] = [:]
    private var keysById: [String: Curve25519.KeyAgreement.PublicKey] = [:]
    private var peerKeyIdByUid: [String: String] = [:]
    private var peerCheckedAt: [String: Date] = [:]
    private var opened: [String: String] = [:]

    private var functions: Functions { Functions.functions(region: "europe-west3") }

    // MARK: - Anzeige

    static func isEncrypted(_ text: String) -> Bool { text.hasPrefix(prefix) }

    /// Text für die Anzeige: entschlüsselt, wenn möglich; sonst ein klarer Hinweis statt Zeichensalat.
    static func displayText(_ text: String) -> String {
        guard isEncrypted(text) else { return text }
        return shared.open(text) ?? featureText("🔒 Verschlüsselte Nachricht – auf diesem Gerät nicht lesbar",
                                                "🔒 Encrypted message – not readable on this device")
    }

    /// Vorschau in Chatliste und Benachrichtigung (der Server bekommt nie Klartext).
    static var previewText: String { featureText("🔒 Verschlüsselte Nachricht", "🔒 Encrypted message") }

    // MARK: - Eigener Schlüssel

    private func ownKey(uid: String) -> Curve25519.KeyAgreement.PrivateKey? {
        lock.lock(); defer { lock.unlock() }
        if let cached = privateKeys[uid] { return cached }
        let account = "chat-e2e-" + uid
        if let data = Keychain.read(account: account), let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data) {
            privateKeys[uid] = key
            return key
        }
        let key = Curve25519.KeyAgreement.PrivateKey()
        guard Keychain.write(account: account, data: key.rawRepresentation) else { return nil }
        privateKeys[uid] = key
        return key
    }

    static func keyId(_ key: Curve25519.KeyAgreement.PublicKey) -> String {
        SHA256.hash(data: key.rawRepresentation).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Veröffentlicht den eigenen öffentlichen Schlüssel einmal je Gerät und Konto (danach nur bei Änderung).
    func ensurePublished() async {
        guard let uid = Auth.auth().currentUser?.uid, let key = ownKey(uid: uid) else { return }
        let id = Self.keyId(key.publicKey)
        let flag = "rv.e2e.published." + uid
        guard UserDefaults.standard.string(forKey: flag) != id else { return }
        do {
            _ = try await functions.httpsCallable("setChatPublicKey").call(["publicKey": key.publicKey.rawRepresentation.base64EncodedString()])
            UserDefaults.standard.set(id, forKey: flag)
        } catch { /* Ohne Netz später erneut; bis dahin bleibt der Chat unverschlüsselt. */ }
    }

    // MARK: - Schlüssel der anderen Person

    /// Holt (höchstens alle 10 Minuten) den öffentlichen Schlüssel der anderen Person. `true` = Verschlüsselung möglich.
    @discardableResult
    func prepare(peerUid: String) async -> Bool {
        lock.lock()
        let fresh = peerCheckedAt[peerUid].map { Date().timeIntervalSince($0) < 600 } ?? false
        let known = peerKeyIdByUid[peerUid]
        lock.unlock()
        if fresh { return known != nil }
        do {
            let result = try await functions.httpsCallable("getChatPublicKey").call(["uid": peerUid])
            let data = result.data as? [String: Any] ?? [:]
            lock.lock(); defer { lock.unlock() }
            peerCheckedAt[peerUid] = Date()
            guard data["available"] as? Bool == true,
                  let encoded = data["publicKey"] as? String, let raw = Data(base64Encoded: encoded),
                  let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw) else {
                peerKeyIdByUid[peerUid] = nil
                return false
            }
            let id = Self.keyId(key)
            keysById[id] = key
            peerKeyIdByUid[peerUid] = id
            return true
        } catch {
            return known != nil
        }
    }

    // MARK: - Ver- und Entschlüsseln

    private static func symmetricKey(own: Curve25519.KeyAgreement.PrivateKey, peer: Curve25519.KeyAgreement.PublicKey, ids: [String]) throws -> SymmetricKey {
        let secret = try own.sharedSecretFromKeyAgreement(with: peer)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("rideverse-chat-v1".utf8),
                                              sharedInfo: Data(ids.sorted().joined(separator: "|").utf8), outputByteCount: 32)
    }

    /// Verschlüsselt für die andere Person; `nil`, wenn das nicht möglich ist (dann wird wie bisher unverschlüsselt gesendet).
    func seal(_ text: String, peerUid: String) async -> String? {
        guard Self.fits(text), let uid = Auth.auth().currentUser?.uid, let own = ownKey(uid: uid) else { return nil }
        await ensurePublished()
        guard await prepare(peerUid: peerUid) else { return nil }
        lock.lock()
        let peerId = peerKeyIdByUid[peerUid]
        let peer = peerId.flatMap { keysById[$0] }
        lock.unlock()
        guard let peerId, let peer else { return nil }
        let ownId = Self.keyId(own.publicKey)
        do {
            let key = try Self.symmetricKey(own: own, peer: peer, ids: [ownId, peerId])
            guard let combined = try AES.GCM.seal(Data(text.utf8), using: key).combined else { return nil }
            let sealed = Self.prefix + ownId + "." + peerId + "." + combined.base64EncodedString()
            guard sealed.count <= ChatMessage.maxLength else { return nil }
            lock.lock(); opened[sealed] = text; lock.unlock()
            return sealed
        } catch {
            return nil
        }
    }

    /// Entschlüsselt eine Nachricht (eigene wie fremde); `nil`, wenn der passende Schlüssel auf diesem Gerät fehlt.
    func open(_ text: String) -> String? {
        lock.lock()
        if let hit = opened[text] { lock.unlock(); return hit }
        lock.unlock()
        guard Self.isEncrypted(text), let uid = Auth.auth().currentUser?.uid, let own = ownKey(uid: uid) else { return nil }
        let parts = text.dropFirst(Self.prefix.count).split(separator: ".", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return nil }
        let ownId = Self.keyId(own.publicKey)
        let peerId: String
        if parts[0] == ownId { peerId = parts[1] } else if parts[1] == ownId { peerId = parts[0] } else { return nil }
        lock.lock()
        let peer = keysById[peerId]
        lock.unlock()
        guard let peer, let combined = Data(base64Encoded: parts[2]) else { return nil }
        do {
            let key = try Self.symmetricKey(own: own, peer: peer, ids: [ownId, peerId])
            let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: combined), using: key)
            guard let result = String(data: plain, encoding: .utf8) else { return nil }
            lock.lock()
            if opened.count > 2000 { opened.removeAll() }
            opened[text] = result
            lock.unlock()
            return result
        } catch {
            return nil
        }
    }
}

/// Minimaler Schlüsselbund-Zugriff (nur dieses Gerät, nach dem ersten Entsperren verfügbar, kein iCloud-Abgleich).
private enum Keychain {
    static let service = "de.cellystudio.rideverse.chat"

    static func read(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    static func write(account: String, data: Data) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
