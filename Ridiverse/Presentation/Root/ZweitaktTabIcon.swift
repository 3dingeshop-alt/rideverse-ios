import SwiftUI

/// Tab-Symbol des Zweitaktkalenders: ein Kalenderblatt, das den Tag des nächsten Termins über dem Monat zeigt (im orangen Feld).
/// Ohne bekannten Termin bleibt das „2T“-Symbol. Der Tag wird von `ZweitaktStore` als „JJJJ-MM-TT“ unter `nextKey` abgelegt.
struct ZweitaktTabIcon: View {
    static let nextKey = "zweitakt.nextDate.v1"
    @AppStorage(ZweitaktTabIcon.nextKey) private var nextDate = ""

    var body: some View {
        if let parts = Self.parts(nextDate) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(lineWidth: 1.6).frame(width: 25, height: 21).offset(y: 4)
                VStack(spacing: 0) {
                    Text(parts.day).font(.system(size: 11, weight: .black, design: .rounded))
                    Text(parts.month).font(.system(size: 6.5, weight: .heavy))
                }
                .foregroundColor(AppColor.onGold)
                .frame(width: 21, height: 15)
                .background(AppColor.orange, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                .offset(y: 8)
                HStack(spacing: 9) { ring; ring }
            }
            .frame(width: 27, height: 26)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(featureText("Zweitakt, nächster Termin \(parts.day). \(parts.month)", "Two-stroke, next event \(parts.day) \(parts.month)")))
        } else {
            Image("TabCalendar2T").renderingMode(.template).resizable().scaledToFit().frame(width: 23, height: 23)
        }
    }

    private var ring: some View { Capsule().frame(width: 2.4, height: 6) }

    /// „2026-12-24“ -> („24“, „DEZ“); vergangene oder ungültige Tage ergeben nil.
    static func parts(_ iso: String, today: String = ZweitaktFetcher.todayISO()) -> (day: String, month: String)? {
        guard iso.count == 10, iso >= today else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return nil }
        let month = DateFormatter()
        month.locale = Locale(identifier: featureText("de_DE", "en_US"))
        month.dateFormat = "MMM"
        let name = month.string(from: date).replacingOccurrences(of: ".", with: "").uppercased()
        return (String(Calendar.current.component(.day, from: date)), name)
    }
}
