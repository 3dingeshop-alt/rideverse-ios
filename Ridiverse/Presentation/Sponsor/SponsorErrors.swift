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

    /// Partner-Vorteile (functions/sponsor-deals.js).
    static func deal(_ error: Error) -> String {
        if let text = dealReason(CallableFailure(error).reason) { return text }
        let nsError = error as NSError
        if nsError.domain == FunctionsErrorDomain, FunctionsErrorCode(rawValue: nsError.code) == .permissionDenied {
            return featureText("Dafür fehlt die Berechtigung.", "You do not have permission for this.")
        }
        return featureText("Das hat nicht geklappt. Prüfe deine Verbindung und versuche es erneut.",
                           "That did not work. Check your connection and try again.")
    }

    static func dealReason(_ reason: String) -> String? {
        switch reason {
        case "DEAL_GONE": return featureText("Diesen Vorteil gibt es nicht mehr.", "This deal no longer exists.")
        case "DEAL_INACTIVE": return featureText("Der Vorteil ist abgelaufen oder vergriffen.", "This deal has expired or is used up.")
        case "PLUS_REQUIRED": return featureText("Dieser Vorteil ist für dein Konto nicht verfügbar.", "This deal is not available for your account.")
        case "SPONSOR_NOT_APPROVED": return featureText("Dein Partner-Konto ist nicht freigeschaltet oder gesperrt.", "Your partner account is not approved or is suspended.")
        case "NOT_SPONSOR": return featureText("Nur für Partner.", "Partners only.")
        case "TOO_MANY_DEALS": return featureText("Du hast schon die Höchstzahl aktiver Vorteile.", "You already have the maximum number of active deals.")
        case "INVALID_TITLE": return featureText("Der Titel braucht 3 bis 60 Zeichen.", "The title needs 3 to 60 characters.")
        case "INVALID_DESCRIPTION": return featureText("Die Beschreibung darf höchstens 300 Zeichen haben.", "The description can have at most 300 characters.")
        case "INVALID_CODE": return featureText("Der Code darf 3 bis 40 Zeichen haben (A–Z, 0–9, - _ .).", "The code can have 3 to 40 characters (A–Z, 0–9, - _ .).")
        case "INVALID_LINK": return featureText("Der Link muss mit https:// beginnen (höchstens 300 Zeichen).", "The link must start with https:// (at most 300 characters).")
        case "INVALID_DAYS": return featureText("Die Laufzeit muss 1 bis 90 Tage sein.", "The duration must be 1 to 90 days.")
        case "INVALID_MAX": return featureText("Das Kontingent muss zwischen 1 und 100.000 liegen.", "The quota must be between 1 and 100,000.")
        default: return nil
        }
    }

    static func showcase(_ error: Error) -> String {
        featureText("Der Showcase konnte nicht geladen werden. Prüfe deine Verbindung.", "Could not load the showcase. Check your connection.")
    }
}
