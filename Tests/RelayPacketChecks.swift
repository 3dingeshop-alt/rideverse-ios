import Foundation
import CryptoKit

/// Prüft `RelayPacket.swift` gegen den gemeinsamen Testvektor (`RelayPacketVector.json`), den auch der Server- und der
/// Android-Test lesen. Die Entschlüsselung hier existiert nur im Test (mit dem Test-Serverschlüssel aus dem Vektor).
@main struct RelayPacketChecks {
    struct Failure: Error, CustomStringConvertible { let description: String }
    static func expect(_ condition: Bool, _ message: String) throws { if !condition { throw Failure(description: message) } }
    static func hex(_ text: String) -> Data {
        var data = Data(); var index = text.startIndex
        while index < text.endIndex { let next = text.index(index, offsetBy: 2); data.append(UInt8(text[index..<next], radix: 16)!); index = next }
        return data
    }

    /// Wie der Server: Signatur prüfen, dann mit dem privaten Serverschlüssel entschlüsseln.
    static func open(_ packet: Data, devicePublicKey: Data, server: P256.KeyAgreement.PrivateKey) throws -> (RelayPacket.Header, RelayPacket.Location?) {
        guard let header = RelayPacket.header(of: packet) else { throw Failure(description: "header") }
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: packet.suffix(64))
        try expect(try P256.Signing.PublicKey(x963Representation: devicePublicKey).isValidSignature(signature, for: packet.prefix(RelayPacket.signed)), "signature")
        let bytes = [UInt8](packet)
        let shared = try server.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: Data(bytes[RelayPacket.header..<RelayPacket.aad])))
        let okm = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(bytes[0..<RelayPacket.header]), sharedInfo: Data("rideverse-relay-v1".utf8), outputByteCount: 44).withUnsafeBytes { Data($0) }
        let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: okm.suffix(12)), ciphertext: Data(bytes[RelayPacket.aad..<91]), tag: Data(bytes[91..<RelayPacket.signed]))
        let plain = [UInt8](try AES.GCM.open(box, using: SymmetricKey(data: okm.prefix(32)), authenticating: Data(bytes[0..<RelayPacket.aad])))
        func int32(_ offset: Int) -> Int32 { Int32(bitPattern: plain[offset..<offset + 4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }) }
        func uint16(_ offset: Int) -> Int { Int(plain[offset]) << 8 | Int(plain[offset + 1]) }
        if int32(0) == 0x7fff_ffff { return (header, nil) }
        return (header, RelayPacket.Location(latitude: Double(int32(0)) / 1e5, longitude: Double(int32(4)) / 1e5, accuracyMeters: Double(uint16(8)),
                                             capturedAt: header.createdAt.addingTimeInterval(-Double(uint16(10)))))
    }

    static func main() throws {
        let path = CommandLine.arguments.dropFirst().first ?? "Tests/RelayPacketVector.json"
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
        let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: hex(vector["serverPrivateScalar"] as! String))
        let serverPublic = hex(vector["serverPublicKey"] as! String)
        try expect(server.publicKey.x963Representation == serverPublic, "server key")
        let expected = vector["location"] as! [String: Any]
        let createdAt = Date(timeIntervalSince1970: (vector["createdAt"] as! Double) / 1000)

        // 1. Der Vektor des Servers wird mit denselben Parametern gelesen.
        let (header, location) = try open(hex(vector["packet"] as! String), devicePublicKey: hex(vector["devicePublicKey"] as! String), server: server)
        try expect(header.automatic == (vector["automatic"] as! Bool) && header.keyIdHex == (vector["keyId"] as! String) && header.createdAt == createdAt, "vector header")
        try expect(location?.latitude == (expected["latitude"] as! Double) && location?.longitude == (expected["longitude"] as! Double) && location?.accuracyMeters == (expected["accuracy"] as! Double), "vector location")
        try expect(location?.capturedAt == Date(timeIntervalSince1970: (expected["capturedAt"] as! Double) / 1000), "vector capture time")
        print("PASS: server vector")

        // 2. Ein hier gebautes Paket besteht dieselbe Prüfung.
        let device = P256.Signing.PrivateKey()
        let wanted = RelayPacket.Location(latitude: 51.33962, longitude: 12.37129, accuracyMeters: 12, capturedAt: createdAt.addingTimeInterval(-45))
        let built = try RelayPacket.build(keyId: hex(vector["keyId"] as! String), createdAt: createdAt, automatic: true, location: wanted, serverPublicKey: serverPublic) { try device.signature(for: $0).rawRepresentation }
        try expect(built.count == RelayPacket.length, "length")
        let (builtHeader, builtLocation) = try open(built, devicePublicKey: device.publicKey.x963Representation, server: server)
        try expect(builtHeader.automatic && builtLocation == wanted, "built packet")
        print("PASS: built packet")

        // 3. Ohne Standort, Manipulation, falsche Länge/Version, Gültigkeit.
        let empty = try RelayPacket.build(keyId: hex(vector["keyId"] as! String), createdAt: createdAt, automatic: false, location: nil, serverPublicKey: serverPublic) { try device.signature(for: $0).rawRepresentation }
        try expect(try open(empty, devicePublicKey: device.publicKey.x963Representation, server: server).1 == nil, "no location")
        for index in [1, 12, 80, 95, 120] {
            var changed = built; changed[index] ^= 1
            try expect((try? open(changed, devicePublicKey: device.publicKey.x963Representation, server: server)) == nil, "tamper \(index)")
        }
        try expect(RelayPacket.header(of: built.prefix(170)) == nil, "short packet")
        var wrongVersion = built; wrongVersion[0] = 2
        try expect(RelayPacket.header(of: wrongVersion) == nil, "version")
        try expect(RelayPacket.fresh(createdAt: createdAt.addingTimeInterval(-RelayPacket.ttl), now: createdAt) && !RelayPacket.fresh(createdAt: createdAt.addingTimeInterval(-RelayPacket.ttl - 1), now: createdAt), "ttl")
        try expect(RelayPacket.fresh(createdAt: createdAt.addingTimeInterval(60), now: createdAt) && !RelayPacket.fresh(createdAt: createdAt.addingTimeInterval(300), now: createdAt), "future")
        print("PASS: edge cases")
        print("Passed relay packet checks.")
    }
}
