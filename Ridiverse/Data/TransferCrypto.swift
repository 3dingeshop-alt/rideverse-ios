import Foundation
import CryptoKit
import CommonCrypto

/// Verschlüsselung der Bluetooth-Übertragung (Gegenstück: Android `TransferCrypto.kt`): PBKDF2 aus Code und Konto-UID,
/// AES-256-GCM über die mit DEFLATE gepackten Daten. Ohne denselben Code und dasselbe Konto ist nichts lesbar.
enum TransferCrypto {
    private static let iterations: UInt32 = 120_000

    struct Keys {
        let cipher: SymmetricKey
        let auth: SymmetricKey
    }

    static func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: .min ... .max) }) }

    static func newCode() -> String { String(format: "%08d", Int.random(in: 0..<100_000_000)) }

    static func derive(code: String, uid: String, salt: Data) -> Keys? {
        let password = "\(code):\(uid)"
        let length = 64
        var derived = [UInt8](repeating: 0, count: length)
        let status = salt.withUnsafeBytes { raw -> Int32 in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                                 raw.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &derived, length)
        }
        guard status == Int32(kCCSuccess) else { return nil }
        return Keys(cipher: SymmetricKey(data: Data(derived[0..<32])), auth: SymmetricKey(data: Data(derived[32..<64])))
    }

    /// Nachweis, dass das neue Handy den Code kennt; 16 Byte passen auch in das kleinste Bluetooth-Paket.
    static func proof(_ keys: Keys, challenge: Data) -> Data {
        Data(Data(HMAC<SHA256>.authenticationCode(for: challenge, using: keys.auth)).prefix(16))
    }

    /// Aufbau: Nonce (12) + Chiffrat + Prüfsumme (16). `.zlib` ist bei Apple rohes DEFLATE (RFC 1951).
    static func seal(_ keys: Keys, text: String) throws -> Data {
        let packed = try (Data(text.utf8) as NSData).compressed(using: .zlib) as Data
        guard let combined = try AES.GCM.seal(packed, using: keys.cipher).combined else { throw CocoaError(.coderInvalidValue) }
        return combined
    }

    static func open(_ keys: Keys, data: Data) throws -> String {
        let packed = try AES.GCM.open(try AES.GCM.SealedBox(combined: data), using: keys.cipher)
        let plain = try (packed as NSData).decompressed(using: .zlib) as Data
        return String(decoding: plain, as: UTF8.self)
    }
}
