import Foundation
import FirebaseFunctions

/// Übersetzt die maschinenlesbaren Fehlergründe (`details.reason`) der Sponsoren-Funktionen in verständliche Texte.
/// Serverseitige Fehlertexte werden nie angezeigt (Vertrag V2-Umbau-Vertrag-Sponsoren.md).
enum SponsorErrorText {
    /// Fehler beim Sponsor-Upload; `nil`, wenn es kein Sponsor-Grund ist (dann gilt die allgemeine Fehlermeldung).
    static func upload(_ error: Error) -> String? {
        switch CallableFailure(error).reason {
        case "SPONSOR_NOT_APPROVED":
            return featureText("Dein Sponsor-Konto ist nicht freigeschaltet oder gesperrt.", "Your sponsor account is not approved or is suspended.")
        case "SPONSOR_QUOTA":
            return featureText("Dein Monatskontingent für Sponsor-Videos ist aufgebraucht.", "Your monthly quota for sponsor videos is used up.")
        default:
            return nil
        }
    }

    static func admin(_ error: Error) -> String {
        switch CallableFailure(error).reason {
        case "INVALID_UID": return featureText("Die Konto-ID ist ungültig.", "The account ID is invalid.")
        case "INVALID_NAME": return featureText("Der Sponsor-Name muss 2 bis 60 Zeichen haben.", "The sponsor name must be 2 to 60 characters.")
        case "INVALID_QUOTA": return featureText("Das Kontingent muss zwischen 0 und 1000 liegen.", "The quota must be between 0 and 1000.")
        case "INVALID_LINK": return featureText("Der Link muss mit https:// beginnen (höchstens 300 Zeichen).", "The link must start with https:// (at most 300 characters).")
        case "USER_NOT_FOUND": return featureText("Dieses Konto gibt es nicht.", "This account does not exist.")
        case "USER_BANNED": return featureText("Dieses Konto ist gesperrt.", "This account is suspended.")
        default: break
        }
        let nsError = error as NSError
        if nsError.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: nsError.code), code == .permissionDenied {
            return featureText("Nur Admins mit bestätigter E-Mail dürfen Sponsoren verwalten.", "Only admins with a verified email can manage sponsors.")
        }
        return featureText("Das hat nicht geklappt. Bitte versuche es erneut.", "That did not work. Please try again.")
    }

    static func showcase(_ error: Error) -> String {
        featureText("Der Showcase konnte nicht geladen werden. Prüfe deine Verbindung.", "Could not load the showcase. Check your connection.")
    }
}
