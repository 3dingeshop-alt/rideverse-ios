import SwiftUI

/// Pushes und Widgets zum Adventskalender öffnen ihn im eigenen Profil (der frühere Advent-Tab ist dem Zweitaktkalender gewichen).
@MainActor final class ProfileRouter: ObservableObject {
    static let shared = ProfileRouter()
    /// Wird von `RootView` gesetzt und vom Profil verbraucht, sobald es sichtbar ist (auch beim ersten Aufbau).
    @Published var pendingAdvent = false
    /// Widget „Reparatur“: Werkstatt mit diesem Bereich öffnen.
    @Published var pendingWorkshop: WorkshopSection?
    /// Nach einem Farbwechsel baut sich die Oberfläche neu auf: danach wieder die Seite „Farbwelt“ öffnen, statt im Profil zu landen.
    @Published var reopenColorWorld = false
    /// Erneutes Tippen auf den Profil-Tab: zurück zum Profil.
    @Published var rootRequest = 0
}

/// Karte „Adventskalender“ im eigenen Profil – nur in der Adventszeit (`AdventSeason.active`), nicht im ☰-Menü.
/// Spiegel zu Android `AdventProfileCard`.
struct AdventProfileCard: View {
    @ObservedObject private var season = AdventSeason.shared
    let action: () -> Void

    var body: some View {
        if season.active {
            Button(action: action) {
                HStack(spacing: RVSpacing.l) {
                    Image(systemName: "snowflake")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(AppColor.onBrand)
                        .frame(width: 48, height: 48)
                        .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featureText("Adventskalender", "Advent calendar")).font(.headline).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Heute: Tür \(min(season.openUpTo, 24))", "Today: door \(min(season.openUpTo, 24))")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
                }
                .rvCard()
                .padding(.horizontal, RVSpacing.l)
                .padding(.vertical, RVSpacing.s)
            }
            .buttonStyle(RVPressStyle(scale: 0.98))
        }
    }
}
