import Foundation

/// Reihenfolge der Videos (22.12.2026): zwei neue, dann ein gut angekommenes, wieder zwei neue usw.
/// Ab und zu beginnt der Feed mit einem guten Video. Sind die neuen aufgebraucht, folgen die übrigen.
enum NewFirstOrder {
    static let freshMillis: Int64 = 72 * 3_600_000
    static let newPerGood = 2
    /// Anteil der Sitzungen, die mit einem guten Video beginnen.
    static let goodStartChance = 0.3

    static func interleave<Element>(new: [Element], good: [Element], startWithGood: Bool) -> [Element] {
        var result: [Element] = [], next = 0
        if startWithGood, let first = good.first { result.append(first); next = 1 }
        for (index, item) in new.enumerated() {
            result.append(item)
            if (index + 1) % newPerGood == 0, next < good.count { result.append(good[next]); next += 1 }
        }
        return result + good.dropFirst(next)
    }

    /// Kein Kanal belegt die guten Plätze allein: erst das beste Video jedes Autors, dann das zweitbeste usw.
    static func spreadAuthors<Element>(_ items: [Element], author: (Element) -> String) -> [Element] {
        var rank: [String: Int] = [:]
        let ranked = items.enumerated().map { offset, item -> (Int, Int, Element) in
            let round = rank[author(item), default: 0]
            rank[author(item)] = round + 1
            return (round, offset, item)
        }
        return ranked.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
    }
}
