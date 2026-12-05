// Verschlüsselung für das Auslesen eines Xiaomi-Scooters (nur Apple-Bibliotheken).
// Angelehnt an mehesbalazs/xiaomi-scooter-4-pro-2, MIT License, Copyright (c) 2026 mehesbalazs
// (Lizenztext: THIRD_PARTY_NOTICES.md in diesem Ordner).

import Foundation
import CryptoKit
import CommonCrypto

enum XiaomiCrypto {
    private static let salt = Data("smartcfg-login-salt".utf8)
    private static let info = Data("smartcfg-login-info".utf8)
    private static let proofNonce = Data((16...27).map { UInt8($0) })
    private static let keyIV = Data([0x7a, 0xa4, 0xc6, 0x8c, 0x59, 0x0d, 0x40, 0x31,
                                     0xb9, 0x80, 0xd9, 0x8b, 0x41, 0x02, 0x38, 0x00])

    // MARK: - Schlüssel

    /// Entschlüsselt den Schlüssel aus dem Xiaomi-Konto mit der Scooter-PIN (AES-128-CBC ohne Padding).
    static func decryptKey(_ encrypted: Data, pin: String) -> Data? {
        guard !encrypted.isEmpty, encrypted.count % 16 == 0 else { return nil }
        let key = Data(Insecure.MD5.hash(data: Data(pin.utf8)))
        var out = [UInt8](repeating: 0, count: encrypted.count)
        let capacity = encrypted.count
        var moved = 0
        let status = key.withUnsafeBytes { keyBytes in
            keyIV.withUnsafeBytes { ivBytes in
                encrypted.withUnsafeBytes { input in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(0),
                            keyBytes.baseAddress, key.count, ivBytes.baseAddress,
                            input.baseAddress, capacity, &out, capacity, &moved)
                }
            }
        }
        guard status == CCCryptorStatus(kCCSuccess), moved == encrypted.count else { return nil }
        return Data(out)
    }

    /// 64 Byte Sitzungsmaterial aus gemeinsamem ECDH-Geheimnis und Scooter-Schlüssel.
    static func derive(shared: Data, scooterKey: Data) -> Data {
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: shared + scooterKey),
                                         salt: salt, info: info, outputByteCount: 64)
        return key.withUnsafeBytes { Data($0) }
    }

    /// Nachweis für die Anmeldung: CRC32 des Scooter-Schlüssels, mit AES-CCM verschlüsselt.
    static func loginProof(derived: Data, scooterPublicKey: Data) -> Data? {
        let bytes = Data(derived)
        guard bytes.count == 64 else { return nil }
        let crc = crc32(scooterPublicKey)
        let plain = Data((0..<4).map { UInt8((crc >> ($0 * 8)) & 0xff) })
        return seal(key: Data(bytes[16..<32]), nonce: proofNonce, plaintext: plain)
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
        }
        return ~crc
    }

    // MARK: - AES-CCM (RFC 3610, ohne Zusatzdaten, 4 Byte Prüfwert) – CryptoKit kann kein CCM.

    private static let tagLength = 4

    static func seal(key: Data, nonce: Data, plaintext: Data) -> Data? {
        let plain = [UInt8](plaintext)
        guard valid(key: key, nonce: nonce, length: plain.count),
              let tag = mac(key: key, nonce: [UInt8](nonce), plain: plain),
              let cipher = crypt(key: key, nonce: [UInt8](nonce), data: plain),
              let mask = block(key: key, counterBlock(nonce: [UInt8](nonce), 0)) else { return nil }
        return Data(cipher + zip(tag, mask).map { $0 ^ $1 })
    }

    /// `nil`, wenn der Prüfwert nicht stimmt.
    static func open(key: Data, nonce: Data, sealed: Data) -> Data? {
        let input = [UInt8](sealed)
        guard input.count >= tagLength, valid(key: key, nonce: nonce, length: input.count - tagLength),
              let plain = crypt(key: key, nonce: [UInt8](nonce), data: Array(input.dropLast(tagLength))),
              let tag = mac(key: key, nonce: [UInt8](nonce), plain: plain),
              let mask = block(key: key, counterBlock(nonce: [UInt8](nonce), 0)) else { return nil }
        let expected = zip(tag, mask).map { $0 ^ $1 }
        var difference: UInt8 = 0
        for (a, b) in zip(expected, input.suffix(tagLength)) { difference |= a ^ b }
        return difference == 0 ? Data(plain) : nil
    }

    private static func valid(key: Data, nonce: Data, length: Int) -> Bool {
        key.count == 16 && (11...13).contains(nonce.count) && length < 4096
    }

    private static func block(key: Data, _ input: [UInt8]) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: 16)
        var moved = 0
        let status = key.withUnsafeBytes { keyBytes in
            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                    keyBytes.baseAddress, key.count, nil, input, 16, &out, 16, &moved)
        }
        return status == CCCryptorStatus(kCCSuccess) && moved == 16 ? out : nil
    }

    private static func lengthBytes(_ value: Int, count: Int) -> [UInt8] {
        (0..<count).reversed().map { UInt8((value >> ($0 * 8)) & 0xff) }
    }

    private static func counterBlock(nonce: [UInt8], _ index: Int) -> [UInt8] {
        let size = 15 - nonce.count
        return [UInt8(size - 1)] + nonce + lengthBytes(index, count: size)
    }

    private static func mac(key: Data, nonce: [UInt8], plain: [UInt8]) -> [UInt8]? {
        let size = 15 - nonce.count
        let flags = UInt8(((tagLength - 2) / 2) << 3 | (size - 1))
        guard var state = block(key: key, [flags] + nonce + lengthBytes(plain.count, count: size)) else { return nil }
        for start in stride(from: 0, to: plain.count, by: 16) {
            for offset in 0..<min(16, plain.count - start) { state[offset] ^= plain[start + offset] }
            guard let next = block(key: key, state) else { return nil }
            state = next
        }
        return Array(state.prefix(tagLength))
    }

    private static func crypt(key: Data, nonce: [UInt8], data: [UInt8]) -> [UInt8]? {
        var output = data
        for start in stride(from: 0, to: data.count, by: 16) {
            guard let stream = block(key: key, counterBlock(nonce: nonce, start / 16 + 1)) else { return nil }
            for offset in 0..<min(16, data.count - start) { output[start + offset] ^= stream[offset] }
        }
        return output
    }
}
