import SwiftUI

/// V15-Schriften der Oberfläche: breite, kräftige Schnitte wie auf Tacho und Typenschild für Überschriften und Zahlen.
/// Fließtext, Namen und Listenzeilen bleiben in der normalen Systemschrift (gut lesbar, längere Namen passen in eine Zeile).
/// Alle Schnitte wachsen mit der Textgröße des Systems mit.
enum RVType {
    /// Großer Seitentitel, Name des aktiven Fahrzeugs.
    static let display = Font.title.weight(.heavy).width(.expanded)
    /// Ein einziges großes Wort in einem Vollbild-Moment (Dankeschön).
    static let celebration = Font.largeTitle.weight(.black).width(.expanded)
    /// Überschrift über einer Gruppe.
    static let section = Font.footnote.weight(.bold).width(.expanded)
    /// Kennzahl (Follower, Kilometer).
    static let number = Font.title3.weight(.heavy).width(.expanded).monospacedDigit()
    /// Name einer Person im Profilkopf.
    static let person = Font.title2.weight(.bold)
}
