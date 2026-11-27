import Foundation

/// Ergebnis eines fehlgeschlagenen Gruppen-Vorgangs für die Anzeige.
struct GroupFailure: Equatable {
    let message: String
    /// true: Das Konto hat kein Plus und das Gruppenlimit erreicht – Plus-Hinweis (`PlusUpsellSheet`) anbieten.
    let offersPlusInfo: Bool
    let limit: Int?
}

/// Übersetzt Fehler beim Erstellen einer Gruppe und beim Annehmen einer Einladung in verständliche Texte
/// (Vertrag release-artifacts/V2-Umbau-Vertrag-Gruppen-Plus.md, Abschnitte 2 und 3). Entschieden wird immer vom Server.
enum GroupErrorMessages {
    /// Nur zur Einordnung eines PERMISSION_DENIED beim Annehmen (Vertrag §3: Gruppen ohne Plus-Ersteller haben 8 Plätze).
    /// Ein Wert aus `getPlusGates` hat Vorrang. Dient nie der Durchsetzung.
    private static let assumedFreeGroupLimit = 8

    /// Fehler von `createChatGroup`: `GROUP_LIMIT` → Limit nennen, bei fehlendem Plus Hinweis anbieten.
    static func create(_ error: Error) -> GroupFailure {
        let failure = CallableFailure(error)
        guard failure.reason == "GROUP_LIMIT" else {
            return GroupFailure(message: error.localizedDescription, offersPlusInfo: false, limit: nil)
        }
        let message = failure.limit.map {
            featureText("Gruppen sind für dich auf \($0) Personen begrenzt.", "Groups are limited to \($0) people for you.")
        } ?? featureText("Die Gruppe ist zu groß.", "The group is too large.")
        return GroupFailure(message: message, offersPlusInfo: failure.plus == false, limit: failure.limit)
    }

    /// Fehler beim Annehmen einer Einladung (Firestore-Regel). PERMISSION_DENIED bei voller Gruppe heißt „Gruppe voll“.
    static func accept(_ error: Error, memberCount: Int) async -> String {
        let cachedFree = await PlusGatesRepository.shared.cachedGates()?.groupMaxMembers?.free
        let freeLimit = cachedFree ?? assumedFreeGroupLimit
        if isFirestorePermissionDenied(error), memberCount >= freeLimit {
            return featureText(
                "Die Gruppe ist voll. Gruppen ohne Plus-Ersteller sind auf \(freeLimit) Personen begrenzt.",
                "The group is full. Groups without a Plus creator are limited to \(freeLimit) people."
            )
        }
        return featureText("Annehmen fehlgeschlagen: ", "Could not accept: ") + error.localizedDescription
    }

    /// Firestore-Fehler PERMISSION_DENIED (gRPC-Code 7, Domain „FIRFirestoreErrorDomain“).
    private static func isFirestorePermissionDenied(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == "FIRFirestoreErrorDomain" && nsError.code == 7
    }
}
