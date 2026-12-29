import AVFoundation
import Foundation

/// Übersetzt technische Fehler beim Laden und Speichern von Videos in einen Satz, der weiterhilft.
enum MediaProblem: Error {
    case storage, interrupted, cloud, other

    init(_ error: Error?) {
        if let known = error as? MediaProblem { self = known; return }
        guard let error else { self = .other; return }
        var current: NSError? = error as NSError
        while let value = current {
            if value.domain == AVFoundationErrorDomain {
                if value.code == AVError.Code.diskFull.rawValue { self = .storage; return }
                if [AVError.Code.operationInterrupted.rawValue, AVError.Code.mediaServicesWereReset.rawValue].contains(value.code) { self = .interrupted; return }
            }
            if value.domain == NSCocoaErrorDomain && value.code == NSFileWriteOutOfSpaceError { self = .storage; return }
            if value.domain == NSPOSIXErrorDomain && value.code == Int(ENOSPC) { self = .storage; return }
            if value.domain == NSURLErrorDomain { self = .cloud; return }
            current = value.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        self = .other
    }

    /// Freier Platz, den iOS für wichtige Dateien bereitstellt; `nil` = unbekannt.
    static func freeBytes() -> Int64? {
        let values = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage, bytes > 0 else { return nil }
        return bytes
    }

    /// Vor dem Speichern prüfen: höchstens 14 Mbit/s Bild plus Ton, doppelt gerechnet, weil danach noch Kopien entstehen.
    static func requireSpace(seconds: Double) throws {
        guard let free = freeBytes() else { return }
        if free < Int64(max(1, seconds) * 1_800_000 * 2) + 100_000_000 { throw MediaProblem.storage }
    }
}
