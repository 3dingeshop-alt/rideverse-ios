import Foundation
import CryptoKit

/// SOS-Weiterleitung ohne Empfang: baut das 171-Byte-Paket, das per Bluetooth weitergereicht wird.
/// Format und Prüfung auf dem Server: `functions/safety-relay-core.js`; Android: `RelayPacket.kt` (identisch).
///
/// Der Standort ist für den Server verschlüsselt (ECDH P-256 + HKDF-SHA256 + AES-256-GCM), das Paket ist mit dem
/// Geräteschlüssel signiert (ECDSA P-256). Es enthält weder Namen noch UID, nur eine zufällige Schlüssel-ID.
/// Dieser Code entschlüsselt nie – das kann nur der Server.
enum RelayPacket {
    static let version: UInt8 = 1
    static let length = 171
    static let signed = 107
    static let header = 14
    static let aad = 79
    static let ttl: TimeInterval = 30 * 60
    private static let future: TimeInterval = 2 * 60
    private static let noLocation: Int32 = 0x7fff_ffff
    private static let info = Data("rideverse-relay-v1".utf8)

    struct Location: Equatable {
        let latitude: Double
        let longitude: Double
        let accuracyMeters: Double
        let capturedAt: Date
    }

    struct Header: Equatable {
        let automatic: Bool
        let keyIdHex: String
        let createdAt: Date
    }

    enum PacketError: Error { case invalidInput }

    /// - Parameters:
    ///   - keyId: 8 Byte, vom Server bei der Anmeldung vergeben
    ///   - serverPublicKey: 65 Byte (unkomprimiert, x963), vom Server bei der Anmeldung geliefert
    ///   - sign: signiert die übergebenen Bytes mit dem Geräteschlüssel (ECDSA P-256 über SHA-256) und liefert r‖s (64 Byte)
    static func build(keyId: Data, createdAt: Date, automatic: Bool, location: Location?, serverPublicKey: Data,
                      sign: (Data) throws -> Data,
                      ephemeral: P256.KeyAgreement.PrivateKey = P256.KeyAgreement.PrivateKey()) throws -> Data {
        guard keyId.count == 8 else { throw PacketError.invalidInput }
        let createdSeconds = UInt32(max(0, createdAt.timeIntervalSince1970))
        var packet = Data([version, automatic ? 1 : 0])
        packet.append(keyId)
        packet.append(bigEndian(createdSeconds))
        packet.append(ephemeral.publicKey.x963Representation)

        var plain = Data()
        if let location {
            plain.append(bigEndian(Int32((location.latitude * 1e5).rounded())))
            plain.append(bigEndian(Int32((location.longitude * 1e5).rounded())))
            plain.append(bigEndian(UInt16(min(65535, max(0, location.accuracyMeters.rounded())))))
            plain.append(bigEndian(UInt16(min(65535, max(0, (Double(createdSeconds) - location.capturedAt.timeIntervalSince1970).rounded())))))
        } else {
            plain.append(bigEndian(noLocation))
            plain.append(Data(count: 8))
        }

        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: serverPublicKey))
        let okm = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: packet.prefix(header), sharedInfo: info, outputByteCount: 44)
            .withUnsafeBytes { Data($0) }
        let sealed = try AES.GCM.seal(plain, using: SymmetricKey(data: okm.prefix(32)), nonce: AES.GCM.Nonce(data: okm.suffix(12)), authenticating: packet)
        packet.append(sealed.ciphertext)
        packet.append(sealed.tag)

        let signature = try sign(packet)
        guard signature.count == 64, packet.count == signed else { throw PacketError.invalidInput }
        packet.append(signature)
        return packet
    }

    /// Unverschlüsselte Kopfdaten eines empfangenen Pakets, oder nil bei falscher Länge/Version.
    static func header(of packet: Data) -> Header? {
        guard packet.count == length, packet.first == version else { return nil }
        let bytes = [UInt8](packet)
        let seconds = bytes[10..<14].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return Header(automatic: bytes[1] & 1 == 1, keyIdHex: bytes[2..<10].map { String(format: "%02x", $0) }.joined(),
                      createdAt: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    /// true, solange das Paket noch weitergereicht werden darf (30 Minuten, nicht aus der Zukunft).
    static func fresh(createdAt: Date, now: Date = Date()) -> Bool {
        createdAt <= now.addingTimeInterval(future) && now.timeIntervalSince(createdAt) <= ttl
    }

    private static func bigEndian<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
