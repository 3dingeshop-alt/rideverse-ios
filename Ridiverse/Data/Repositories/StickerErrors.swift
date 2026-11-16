import Foundation
import FirebaseFunctions

extension Error {
    var stickerErrorMessage:String {
        if let failure=self as? StickerHTTPError {
            switch failure {
            case .status(429): return featureText("GIPHY hat sein Anfragelimit erreicht. Bitte später erneut versuchen.","GIPHY has reached its request limit. Please try again later.")
            case .tooLarge:return featureText("Die Stickerdatei ist zu groß. Bitte einen anderen Sticker wählen.","This sticker file is too large. Please choose another sticker.")
            default:return featureText("Der Sticker konnte nicht geladen werden. Bitte erneut versuchen.","Could not load this sticker. Please try again.")
            }
        }
        let error=self as NSError
        if error.domain==FunctionsErrorDomain {
            switch FunctionsErrorCode(rawValue:error.code) {
            case .unauthenticated:return featureText("Bitte erneut anmelden und dann den Sticker senden.","Please sign in again, then send the sticker.")
            case .permissionDenied:return featureText("Dieser Vorgang ist für dein Konto nicht freigegeben. Eigene Sticker erstellen benötigt Plus.","This action is not available for your account. Creating your own stickers requires Plus.")
            case .resourceExhausted:return featureText("Zu viele Anfragen. Bitte kurz warten und erneut senden.","Too many requests. Please wait a moment and retry.")
            case .notFound:return featureText("Der Beitrag oder Sticker ist nicht mehr verfügbar.","This post or sticker is no longer available.")
            case .invalidArgument:return featureText("Die Sticker-Anfrage konnte nicht gelesen werden. Bitte den Sticker erneut auswählen.","The sticker request could not be read. Please select the sticker again.")
            default:break
            }
        }
        return featureText("Senden fehlgeschlagen. Deine Auswahl bleibt erhalten. Bitte erneut versuchen.","Sending failed. Your selection has been kept. Please retry.")
    }
}
