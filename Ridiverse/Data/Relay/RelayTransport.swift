import Foundation
import CryptoKit

/// Wire format shared with Android RelayBle: count byte followed by at most two 171-byte packets.
enum RelayTransport {
    static let service = "7d3a0001-5c1e-4b0e-9f6a-526964657273"
    static let characteristic = "7d3a0002-5c1e-4b0e-9f6a-526964657273"
    static func encode(_ packets: [Data]) -> Data {
        let chosen = Array(packets.filter { $0.count == RelayPacket.length }.prefix(2))
        return chosen.reduce(Data([UInt8(chosen.count)])) { $0 + $1 }
    }
    static func decode(_ data: Data) -> [Data] {
        guard let count = data.first, count <= 2, data.count == 1 + Int(count) * RelayPacket.length else { return [] }
        return (0..<Int(count)).map { index in
            let start = 1 + index * RelayPacket.length
            return data.subdata(in: start..<(start + RelayPacket.length))
        }
    }
    struct Queue: Codable {
        var entries: [Data] = []
        var seen: [String: Date] = [:]
        static func digest(_ packet: Data) -> String { SHA256.hash(data: packet).map { String(format: "%02x", $0) }.joined() }
        mutating func prune(now: Date = Date()) {
            entries.removeAll { packet in
                guard let header = RelayPacket.header(of: packet) else { return true }
                return !RelayPacket.fresh(createdAt: header.createdAt, now: now)
            }
            seen = seen.filter { now.timeIntervalSince($0.value) <= RelayPacket.ttl + 600 }
        }
        mutating func offer(_ packet: Data, now: Date = Date()) -> Bool {
            prune(now: now)
            guard let header = RelayPacket.header(of: packet), RelayPacket.fresh(createdAt: header.createdAt, now: now), seen[Self.digest(packet)] == nil else { return false }
            seen[Self.digest(packet)] = now
            entries.append(packet)
            entries = Array(entries.suffix(6))
            return true
        }
    }
}
