import Foundation

/// Reihenfolge der Videos (22.12.2026): Neue, noch nicht gesehene Videos kommen zuerst (neueste vorn).
/// Nach je `newPerOlder` neuen folgt ein älteres, das gut angekommen ist. Sind die neuen aufgebraucht, folgen die übrigen.
enum NewFirstOrder {
    static let freshMillis: Int64 = 72 * 3_600_000
    static let newPerOlder = 3

    static func interleave<Element>(new: [Element], older: [Element]) -> [Element] {
        var result: [Element] = [], next = 0
        for (index, item) in new.enumerated() {
            result.append(item)
            if (index + 1) % newPerOlder == 0, next < older.count { result.append(older[next]); next += 1 }
        }
        return result + older.dropFirst(next)
    }
}
