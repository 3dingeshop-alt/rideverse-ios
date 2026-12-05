import Foundation

// Prüfwerte unabhängig mit Node.js (crypto: aes-128-ccm, aes-128-cbc, hkdf, crc32) erzeugt.
@main struct XiaomiProtocolChecks {
    static func seq(_ start: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8((start + $0) & 0xff) }) }
    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    static func main() {
        let key = seq(0x40, 16), nonce = seq(0x10, 12)
        let ccm: [(Int, String)] = [
            (0, "d2ca8861"), (1, "c37947b9fc"), (9, "c3922189d5973a5abb48cc78b5"),
            (16, "c3922189d5973a5abb3ccaccedb7c72b2b7a8afd"),
            (23, "c3922189d5973a5abb3ccaccedb7c72b41568af98462aa1f6b73fe"),
            (40, "c3922189d5973a5abb3ccaccedb7c72b41568af98462aa85743bf1f436da2cc38c57cf400e0218ce85df204c")
        ]
        for (length, expected) in ccm {
            let sealed = XiaomiCrypto.seal(key: key, nonce: nonce, plaintext: seq(0, length))!
            precondition(hex(sealed) == expected, "CCM seal \(length)")
            precondition(XiaomiCrypto.open(key: key, nonce: nonce, sealed: sealed) == seq(0, length), "CCM open \(length)")
            var broken = sealed
            broken[broken.count - 1] ^= 1
            precondition(XiaomiCrypto.open(key: key, nonce: nonce, sealed: broken) == nil, "CCM accepted a broken tag")
        }
        precondition(XiaomiCrypto.open(key: key, nonce: nonce, sealed: Data([1, 2])) == nil)

        let scooterKey = seq(0xa0, 32)
        let encrypted = XiaomiKeyInput.parse("acf6fb3d9b85f7d49256ae50a497c3a2 876dc29b46dc74fef06d9c7855252c2d")!
        precondition(XiaomiCrypto.decryptKey(encrypted, pin: "123456") == scooterKey, "key decrypt")
        precondition(XiaomiKeyInput.parse("abc") == nil && XiaomiKeyInput.parse(String(repeating: "g", count: 64)) == nil)

        let derived = XiaomiCrypto.derive(shared: seq(1, 32), scooterKey: scooterKey)
        precondition(hex(derived) == "7179b8390b7bdeb385e98769bcaff719a3d686bec46289a8c70a214c8d5a011f9966ef057bcae7481125a5c87b60ae2058e966686b960b75ea00905f45ba9819", "HKDF")
        precondition(XiaomiCrypto.crc32(seq(0, 64)) == 0x100e_ce8c, "CRC32")
        precondition(hex(XiaomiCrypto.loginProof(derived: derived, scooterPublicKey: seq(0, 64))!) == "2acc10369f7d2233", "proof")

        let keys = XiaomiSessionKeys(derived: derived)!
        let request = XiaomiFrame.get(siid: 1, piid: 2)
        precondition(hex(request) == "092001000201010200", "GET frame")
        precondition(hex(XiaomiFrame.encrypt(request, keys: keys, counter: 5)!) == "050099c285c0e3e002160fd99dc01b", "SPEC encrypt")

        // Antwort: Kopf, siid 1, piid 2, Status 0, Länge 1, Wert 80
        let answer = Data([0x0e, 0x20, 1, 0, 3, 1, 1, 2, 0, 0, 0, 1, 0x10, 80])
        precondition(XiaomiFrame.value(in: answer, siid: 1, piid: 2) == Data([80]), "response")
        precondition(XiaomiFrame.value(in: answer, siid: 1, piid: 3) == nil, "wrong property accepted")
        var failed = answer
        failed[9] = 1
        precondition(XiaomiFrame.value(in: failed, siid: 1, piid: 2) == nil, "error status accepted")
        precondition(XiaomiFrame.value(in: Data(answer.prefix(13)), siid: 1, piid: 2) == nil, "truncated accepted")

        precondition(XiaomiProperty.battery.number(from: Data([80])) == 80)
        precondition(XiaomiProperty.battery.number(from: Data([200])) == nil)
        precondition(XiaomiProperty.batteryTemperature.number(from: Data([0xfb])) == -5)
        precondition(XiaomiProperty.charging.number(from: Data([1])) == 1)
        // 123400.0 als Float (little endian) → 1234 km
        let distance = withUnsafeBytes(of: Float(123_400).bitPattern.littleEndian) { Data($0) }
        precondition(XiaomiProperty.totalDistance.number(from: distance) == 1234)
        precondition(XiaomiProperty.totalDistance.number(from: Data([1, 2])) == nil)
        precondition(Set(XiaomiProperty.allCases.map { "\($0.address.siid).\($0.address.piid)" }).count == XiaomiProperty.allCases.count)
        print("Xiaomi protocol checks passed")
    }
}
