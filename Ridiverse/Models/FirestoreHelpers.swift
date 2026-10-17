import Foundation

extension Int64 {
    /// Aktuelle Zeit als Unix-Millisekunden (wie System.currentTimeMillis() auf Android).
    static var nowMillis: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

/// Kleine Lesehilfen für Firestore-Dictionaries: fehlende/falsche Felder fallen auf einen Default
/// zurück (wie die Kotlin-Default-Parameter auf Android), statt das ganze Dokument zu verwerfen.
extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String? { self[key] as? String }
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func int(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? 0 }
    func int64(_ key: String) -> Int64 { (self[key] as? NSNumber)?.int64Value ?? 0 }
    func optInt(_ key: String) -> Int? { (self[key] as? NSNumber)?.intValue }
    func optInt64(_ key: String) -> Int64? { (self[key] as? NSNumber)?.int64Value }
    func bool(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func strings(_ key: String) -> [String] { self[key] as? [String] ?? [] }
}
