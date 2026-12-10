import SwiftUI

/// Erklärt die Vorteile von Rideverse Plus, wenn eine Funktion Plus voraussetzt (z. B. Gruppenlimit, Voice Chat).
///
/// WICHTIG (App-Store-Review): Auf iOS gibt es keinen Plus-Kauf. Dieses Sheet enthält deshalb bewusst
/// KEINEN Kauf-Button, KEINE Preisangabe und keinen Verweis auf andere Plattformen oder Bezahlwege.
/// Es erklärt nur und verweist neutral auf die Verwaltung von Plus im eigenen Konto.
struct PlusUpsellSheet: View {
    enum Reason: Equatable {
        /// Gruppenlimit erreicht; `limit` = Grenze für das Konto laut Server (kann fehlen).
        case groupLimit(limit: Int?)
        case groupVoice
        case general
    }

    let reason: Reason
    /// Werte vom Server (`getPlusGates`); fehlt er, werden keine Zahlen genannt.
    var gates: PlusGates?

    @Environment(\.dismiss) private var dismiss

    init(reason: Reason, gates: PlusGates? = nil) {
        self.reason = reason
        self.gates = gates
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                header
                Text(reasonText)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.horizontal, RVSpacing.l)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(benefits) { benefit in
                        RVListRow(icon: benefit.icon, title: benefit.title, showsChevron: false)
                        RVDivider(inset: RVSpacing.l + 36 + RVSpacing.m)
                    }
                }
                Text(featureText("Diese Funktion wird über deine Aktivität in der Community freigeschaltet.", "This feature is unlocked through your activity in the community."))
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.horizontal, RVSpacing.l)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, RVSpacing.xl)
            .padding(.bottom, RVSpacing.l)
        }
        // Der Knopf bleibt unten fest sichtbar – auch in der mittleren Sheet-Höhe, in der der Inhalt sonst abgeschnitten wäre.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Verstanden", "Got it"))) { dismiss() }
                .padding(.horizontal, RVSpacing.l)
                .padding(.vertical, RVSpacing.m)
                .background(.ultraThinMaterial)
        }
        .rvGlassSheet()
        // Nur volle Höhe: In der mittleren Höhe verschwand der Hinweistext hinter dem Knopf.
        .presentationDetents([.large])
    }

    private var header: some View {
        HStack(spacing: RVSpacing.m) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundColor(AppColor.onBrand)
                .frame(width: 48, height: 48)
                .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .accessibilityHidden(true)
            Text(featureText("Community-Freischaltung", "Community access")).font(.title3.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RVSpacing.l)
    }

    private var reasonText: String {
        switch reason {
        case .groupLimit(let limit):
            let base = limit.map {
                featureText("Gruppen sind für dich auf \($0) Personen begrenzt.", "Groups are limited to \($0) people for you.")
            } ?? featureText("Deine Gruppe hat ihre Größe erreicht.", "Your group has reached its size limit.")
            return base + " " + featureText("Gruppen, die ein Plus-Mitglied erstellt, bieten mehr Platz.", "Groups created by a Plus member have more room.")
        case .groupVoice:
            return featureText("Voice Chat gibt es in Gruppen, deren Ersteller Plus hat.", "Voice chat is available in groups whose creator has Plus.")
        case .general:
            return featureText("Zusätzliche Funktionen werden durch Community-Aktivität freigeschaltet.", "Additional features are unlocked through community activity.")
        }
    }

    private struct Benefit: Identifiable {
        let id: String
        let icon: String
        let title: String
    }

    private var benefits: [Benefit] {
        var list: [Benefit] = [
            Benefit(id: "groups", icon: "person.3.fill", title: groupsTitle),
            Benefit(id: "voice", icon: "mic.fill", title: featureText("Voice Chat in deinen Gruppen", "Voice chat in your groups")),
        ]
        if let stories = gates?.storiesPerDay {
            list.append(Benefit(id: "stories", icon: "photo.on.rectangle", title: featureText("Bis zu \(stories.plus) Stories pro Tag", "Up to \(stories.plus) stories per day")))
        }
        list.append(Benefit(id: "ai", icon: "sparkles", title: featureText("KI-Chat mit Bilddiagnose", "AI chat with image diagnosis")))
        list.append(Benefit(id: "video", icon: "film", title: featureText("Längere Videos", "Longer videos")))
        list.append(Benefit(id: "ads", icon: "nosign", title: featureText("Werbefreier Feed", "Ad-free feed")))
        return list
    }

    private var groupsTitle: String {
        if let plusLimit = gates?.groupMaxMembers?.plus {
            return featureText("Gruppen mit bis zu \(plusLimit) Personen", "Groups of up to \(plusLimit) people")
        }
        return featureText("Größere Gruppen", "Larger groups")
    }
}
