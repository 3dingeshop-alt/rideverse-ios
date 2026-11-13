import Foundation

@main struct RelayTransportChecks {
    static func expect(_ value: Bool, _ label: String) { precondition(value, label) }
    static func main() throws {
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
        guard let packetHex = vector.values.compactMap({ $0 as? String }).first(where: { $0.count == RelayPacket.length * 2 }) else { fatalError("packet fixture missing") }
        let packet = Data(stride(from: 0, to: packetHex.count, by: 2).map { offset -> UInt8 in
            let start = packetHex.index(packetHex.startIndex, offsetBy: offset)
            return UInt8(packetHex[start..<packetHex.index(start, offsetBy: 2)], radix: 16)!
        })
        let header = RelayPacket.header(of: packet)!
        expect(RelayTransport.decode(RelayTransport.encode([packet, packet])) == [packet, packet], "Android GATT framing roundtrip")
        expect(RelayTransport.decode(Data([3]) + packet + packet + packet).isEmpty, "GATT overflow rejected")
        expect(RelayTransport.decode(Data([1]) + packet.dropLast()).isEmpty, "truncated packet rejected")
        expect(RelayTransport.decode(Data([0])).isEmpty, "empty advertisement")
        var queue = RelayTransport.Queue()
        expect(queue.offer(packet, now: header.createdAt), "valid packet queued")
        expect(!queue.offer(packet, now: header.createdAt), "duplicate rejected")
        queue.entries.removeAll()
        expect(!queue.offer(packet, now: header.createdAt.addingTimeInterval(10)), "delivered packet remains deduplicated")
        var restored = try JSONDecoder().decode(RelayTransport.Queue.self, from: JSONEncoder().encode(queue))
        expect(!restored.offer(packet, now: header.createdAt.addingTimeInterval(20)), "deduplication survives restart")
        restored.prune(now: header.createdAt.addingTimeInterval(RelayPacket.ttl + 601))
        expect(restored.seen.isEmpty, "deduplication expires")
        expect(!restored.offer(packet, now: header.createdAt.addingTimeInterval(RelayPacket.ttl + 1)), "expired packet rejected")
        expect(!restored.offer(packet, now: header.createdAt.addingTimeInterval(-121)), "future packet rejected")
        print("Passed Android/iOS relay transport and persistence checks.")
    }
}
