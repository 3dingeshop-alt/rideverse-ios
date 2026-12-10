import SwiftUI

/// Prüft nach der Anmeldung, ob der aktuellen Fassung der Nutzungsbedingungen zugestimmt wurde.
/// Fehlt die Zustimmung (neues Konto oder neue Fassung), erscheint ein nicht wegwischbares Vollbild.
/// Ist der Server nicht erreichbar oder noch nicht aktualisiert, wird nicht blockiert (kein Aussperren).
@MainActor final class LegalConsentViewModel: ObservableObject {
    @Published var state: LegalConsentState?
    @Published var busy = false
    @Published var error: String?
    private let repository = LegalConsentRepository()
    private var checkedUid: String?

    var mustAccept: Bool { state?.required == true }

    func check(uid: String?) async {
        guard let uid else { state = nil; checkedUid = nil; return }
        guard uid != checkedUid else { return }
        do { state = try await repository.load(); checkedUid = uid } catch { state = nil }
    }

    func accept(emailUpdates: Bool) async {
        guard let version = state?.currentVersion, !busy else { return }
        busy = true; defer { busy = false }
        do { state = try await repository.accept(version: version, emailUpdates: emailUpdates); error = nil }
        catch {
            self.error = featureText("Die Zustimmung konnte nicht gespeichert werden. Bitte versuche es erneut.", "Your consent could not be saved. Please try again.")
            if let fresh = try? await repository.load() { state = fresh }
        }
    }
}

struct LegalConsentView: View {
    @ObservedObject var model: LegalConsentViewModel
    @State private var accepted = false
    @State private var emailUpdates = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundColor(AppColor.accent)
                Text(featureText("Nutzungsbedingungen", "Terms of use"))
                    .font(.title2.bold())
                    .foregroundColor(AppColor.textPrimary)
                Text(featureText("Bitte stimme den aktuellen Nutzungsbedingungen und der Datenschutzerklärung zu, um RideVerse weiter zu nutzen. RideVerse ist kostenlos und zeigt keine Werbung.", "Please accept the current terms of use and privacy policy to keep using RideVerse. RideVerse is free and shows no ads."))
                    .font(.subheadline)
                    .foregroundColor(AppColor.textSecondary)
                Text(featureText("Wir dulden keine beleidigenden, bedrohlichen oder sonst unzulässigen Inhalte. Du kannst Beiträge und Profile melden sowie Nutzer blockieren; gemeldete Inhalte werden geprüft und bei Verstößen entfernt.", "Objectionable, abusive and threatening content is not tolerated. You can report posts and profiles and block users; reports are reviewed and violating content is removed."))
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)

                HStack(spacing: RVSpacing.l) {
                    if let url = model.state?.termsURL { Link(featureText("Nutzungsbedingungen lesen", "Read terms"), destination: url) }
                    if let url = model.state?.privacyURL { Link(featureText("Datenschutz lesen", "Read privacy policy"), destination: url) }
                }
                .font(.subheadline.weight(.semibold))
                .tint(AppColor.accent)

                VStack(alignment: .leading, spacing: 0) {
                    consentRow(isOn: $accepted,
                               title: featureText("Ich akzeptiere die Nutzungsbedingungen und die Datenschutzerklärung.", "I accept the terms of use and the privacy policy."),
                               detail: featureText("Pflicht", "Required"))
                    Divider().overlay(AppColor.separator)
                    consentRow(isOn: $emailUpdates,
                               title: featureText("Ich möchte gelegentlich Feedback-Umfragen und Neuigkeiten per E-Mail erhalten.", "I'd like to occasionally receive feedback surveys and news by email."),
                               detail: featureText("Freiwillig · jederzeit in Privatsphäre änderbar", "Optional · change any time in Privacy"))
                }
                .padding(.horizontal, RVSpacing.m)
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))

                Text(featureText("Wichtige E-Mails zu deinem Konto, zur Sicherheit und zu SOS-Meldungen erhältst du unabhängig davon.", "You will still receive important emails about your account, security and SOS alerts."))
                    .font(.footnote)
                    .foregroundColor(AppColor.textSecondary)

                if let error = model.error {
                    Text(error).font(.footnote).foregroundColor(AppColor.error)
                }

                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Zustimmen und weiter", "Accept and continue")),
                                       isLoading: model.busy, isEnabled: accepted) {
                    Task { await model.accept(emailUpdates: emailUpdates) }
                }
            }
            .padding(RVSpacing.xl)
        }
        .background(RVBackdrop())
        .interactiveDismissDisabled()
        .onAppear { emailUpdates = model.state?.emailUpdates ?? false }
    }

    private func consentRow(isOn: Binding<Bool>, title: String, detail: String) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text(title).font(.subheadline).foregroundColor(AppColor.textPrimary)
                Text(detail).font(.caption).foregroundColor(AppColor.textSecondary)
            }
        }
        .tint(AppColor.accent)
        .padding(.vertical, RVSpacing.m)
    }
}

extension View {
    /// Legt das Zustimmungs-Vollbild über die App, solange für das angemeldete Konto eine Zustimmung fehlt.
    func legalConsentGate(uid: String?, model: LegalConsentViewModel) -> some View {
        self
            .task(id: uid) { await model.check(uid: uid) }
            .fullScreenCover(isPresented: Binding(get: { uid != nil && model.mustAccept }, set: { _ in })) {
                LegalConsentView(model: model)
            }
    }
}
