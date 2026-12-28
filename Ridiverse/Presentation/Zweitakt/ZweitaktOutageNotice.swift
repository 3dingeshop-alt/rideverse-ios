import SwiftUI

/// Hinweis, wenn die Termine nicht aktualisiert werden konnten: der Zweitaktkalender (oder unser Server bzw. dein Netz) ist gerade
/// nicht erreichbar. Mit Stand zeigt die App weiter die gespeicherten Termine, ohne Stand bleibt nur der Hinweis.
struct ZweitaktOutageNotice: View {
    let hasSnapshot: Bool
    /// Das iPhone selbst hat keine Verbindung (dann liegt es nicht am Zweitaktkalender).
    var isOffline = false

    var body: some View {
        HStack(alignment: .top, spacing: RVSpacing.s) {
            Image(systemName: isOffline ? "wifi.slash" : "exclamationmark.triangle.fill").foregroundColor(AppColor.warning)
            Text(message)
                .font(.footnote).foregroundColor(AppColor.textPrimary)
                .multilineTextAlignment(.leading)
        }
        .padding(RVSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.s))
        .accessibilityElement(children: .combine)
    }

    private var message: String {
        if isOffline {
            return hasSnapshot
                ? featureText("Keine Internetverbindung. Du siehst die zuletzt gespeicherten Termine; sie können veraltet sein.",
                              "No internet connection. You are seeing the last saved events; they may be out of date.")
                : featureText("Keine Internetverbindung. Die Termine konnten nicht geladen werden.",
                              "No internet connection. The events could not be loaded.")
        }
        return hasSnapshot
            ? featureText("Der Zweitaktkalender ist gerade nicht erreichbar. Du siehst die zuletzt gespeicherten Termine; sie können veraltet sein.",
                          "Zweitaktkalender is currently unreachable. You are seeing the last saved events; they may be out of date.")
            : featureText("Der Zweitaktkalender ist gerade nicht erreichbar oder du hast keine Verbindung. Die Termine konnten nicht geladen werden.",
                          "Zweitaktkalender is currently unreachable or you are offline. The events could not be loaded.")
    }
}
