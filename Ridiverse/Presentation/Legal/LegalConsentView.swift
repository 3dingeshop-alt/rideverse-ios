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

    /// Wer schon einmal zugestimmt hat, sieht „aktualisiert“ statt der Erstbegrüßung.
    private var isUpdate: Bool { model.state?.acceptedVersion != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                Image(systemName: isUpdate ? "sparkles" : "checkmark.shield.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(AppColor.onBrand)
                    .frame(width: 84, height: 84)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.xl, style: .continuous))
                    .padding(.top, RVSpacing.xl)
                VStack(spacing: RVSpacing.s) {
                    Text(isUpdate ? featureText("Neue Bedingungen", "Updated terms") : featureText("Willkommen bei RideVerse", "Welcome to RideVerse"))
                        .font(.title.bold()).foregroundColor(AppColor.textPrimary)
                    Text(isUpdate ? featureText("Wir haben unsere Nutzungsbedingungen aktualisiert. Schau kurz rein und stimme zu, dann geht es weiter.", "We updated our terms of use. Take a quick look and accept to continue.")
                                  : featureText("Kurz die Regeln, dann geht es los. RideVerse ist kostenlos und ohne Werbung.", "Just the rules and you are good to go. RideVerse is free and ad-free."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: 0) {
                    if let url = model.state?.termsURL { documentRow(url, "doc.text", featureText("Nutzungsbedingungen lesen", "Read terms")) }
                    Divider().overlay(AppColor.separator)
                    if let url = model.state?.privacyURL { documentRow(url, "lock.shield", featureText("Datenschutz lesen", "Read privacy policy")) }
                }
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))

                VStack(alignment: .leading, spacing: 0) {
                    consentRow(isOn: $accepted,
                               title: featureText("Ich akzeptiere die Nutzungsbedingungen und die Datenschutzerklärung.", "I accept the terms of use and the privacy policy."),
                               detail: featureText("Pflicht", "Required"))
                    Divider().overlay(AppColor.separator)
                    consentRow(isOn: $emailUpdates,
                               title: featureText("Ich möchte gelegentlich Feedback-Umfragen und Neuigkeiten per E-Mail erhalten.", "I'd like to occasionally receive feedback surveys and news by email."),
                               detail: featureText("Freiwillig · jederzeit in Privatsphäre änderbar", "Optional · change any time in Privacy"))
                }
                .padding(.horizontal, RVSpacing.l)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))

                Text(featureText("Wir dulden keine beleidigenden, bedrohlichen oder sonst unzulässigen Inhalte. Du kannst Beiträge und Profile melden sowie Nutzer blockieren; gemeldete Inhalte werden geprüft und bei Verstößen entfernt, Konten können gesperrt werden.",
                                 "We do not tolerate abusive, threatening or otherwise objectionable content. You can report posts and profiles and block users; reported content is reviewed and removed if it breaks the rules, and accounts can be suspended."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                Text(featureText("Wichtige E-Mails zu deinem Konto, zur Sicherheit und zu SOS-Meldungen erhältst du unabhängig davon.", "You will still receive important emails about your account, safety and SOS alerts."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            }
            .padding(.horizontal, RVSpacing.xl)
            .padding(.bottom, RVSpacing.xl)
        }
        .safeAreaInset(edge: .bottom) {
            RidiversePrimaryButton(title: LocalizedStringKey(featureText("Zustimmen und weiter", "Accept and continue")),
                                   isLoading: model.busy, isEnabled: accepted) {
                Task { await model.accept(emailUpdates: emailUpdates) }
            }
            .padding(.horizontal, RVSpacing.xl)
            .padding(.vertical, RVSpacing.m)
            .background(.ultraThinMaterial)
        }
        .background(RVBackdrop())
        .interactiveDismissDisabled()
        .onAppear { emailUpdates = model.state?.emailUpdates ?? false }
    }

    private func documentRow(_ url: URL, _ icon: String, _ title: String) -> some View {
        Link(destination: url) {
            HStack(spacing: RVSpacing.m) {
                Image(systemName: icon).foregroundColor(AppColor.accent).frame(width: 24)
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.l)
        }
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
