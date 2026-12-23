import Foundation
import CoreBluetooth

/// Bluetooth-Protokoll für „Handy wechseln“ (Gegenstück: Android `TransferBle.kt`). Das alte Handy bietet den Dienst an:
/// INFO lesen (Version, Salz, Aufgabe, Länge) → AUTH schreiben (Nachweis) → je Stück REQUEST (Stelle, Länge) schreiben und
/// DATA lesen → REQUEST mit `done` schreiben.
enum TransferBle {
    static let service = CBUUID(string: "B3E1C5A0-7A44-4F0E-9C1D-2F6B8D4E9A10")
    static let info = CBUUID(string: "B3E1C5A1-7A44-4F0E-9C1D-2F6B8D4E9A10")
    static let auth = CBUUID(string: "B3E1C5A2-7A44-4F0E-9C1D-2F6B8D4E9A10")
    static let request = CBUUID(string: "B3E1C5A3-7A44-4F0E-9C1D-2F6B8D4E9A10")
    static let data = CBUUID(string: "B3E1C5A4-7A44-4F0E-9C1D-2F6B8D4E9A10")

    static let protocolVersion: UInt8 = 1
    static let saltSize = 16
    static let challengeSize = 16
    static let done: UInt32 = 0xFFFF_FFFF
    static let maxChunk = 512
    static let maxPayload = 2 * 1024 * 1024
    static let maxAttempts = 5
    static let lifetime: TimeInterval = 10 * 60

    struct Info {
        let salt: Data
        let challenge: Data
        let length: Int
    }

    static func infoValue(salt: Data, challenge: Data, length: Int) -> Data {
        Data([protocolVersion]) + salt + challenge + bigEndian(UInt32(length), bytes: 4)
    }

    static func parseInfo(_ value: Data) -> Info? {
        let bytes = [UInt8](value)
        guard bytes.count == 1 + saltSize + challengeSize + 4, bytes[0] == protocolVersion else { return nil }
        let length = Int(number(bytes.suffix(4)))
        guard length > 0, length <= maxPayload else { return nil }
        return Info(salt: Data(bytes[1..<(1 + saltSize)]), challenge: Data(bytes[(1 + saltSize)..<(1 + saltSize + challengeSize)]), length: length)
    }

    static func requestValue(offset: UInt32, length: Int) -> Data {
        bigEndian(offset, bytes: 4) + bigEndian(UInt32(length), bytes: 2)
    }

    static func parseRequest(_ value: Data) -> (offset: UInt32, length: Int)? {
        let bytes = [UInt8](value)
        guard bytes.count == 6 else { return nil }
        return (number(bytes.prefix(4)), Int(number(bytes.suffix(2))))
    }

    private static func bigEndian(_ value: UInt32, bytes: Int) -> Data {
        Data((0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * (bytes - 1 - $0))) })
    }

    private static func number(_ bytes: ArraySlice<UInt8>) -> UInt32 { bytes.reduce(0) { ($0 << 8) | UInt32($1) } }
}

/// Stand der Bluetooth-Übertragung für die Anzeige.
struct TransferStatus {
    let text: String
    var progress: Double? = nil
    var finished = false
    var failed = false
    var running: Bool { !finished && !failed }
}
