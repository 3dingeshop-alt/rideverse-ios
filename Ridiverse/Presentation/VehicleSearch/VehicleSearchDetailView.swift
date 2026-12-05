import SwiftUI

/// Eine Suche ansehen. Besitzer sehen Hinweise und beenden die Suche, andere geben Hinweise oder melden sie.
@MainActor
struct VehicleSearchDetailView: View {
    let searchId: String
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var detail: VehicleSearchDetail?
    @State private var loadError: String?
    @State private var toast: String?
    @State private var showShare = false
    @State private var showHint = false
    @State private var confirmEnd = false
    @State private var confirmReport = false
    @State private var busy = false

    private let repository = VehicleSearchRepository()

    var body: some View {
        Group {
            if let detail { content(detail) }
            else if let loadError { ErrorStateView(message: loadError) { Task { await load() } } }
            else { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(detail?.summary.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .sheet(isPresented: $showShare) { if let detail { VehicleSearchShareView(detail: detail) } }
        .sheet(isPresented: $showHint) {
            VehicleSearchHintSheet(searchId: searchId) {
                toast = featureText("Danke! Der Hinweis wurde gesendet.", "Thank you! Your tip was sent.")
            }
        }
        .confirmationDialog(featureText("Suche beenden?", "End search?"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(featureText("Beenden und löschen", "End and delete"), role: .destructive) {
                Task { await run { try await repository.end(searchId) } }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Foto, Angaben und Hinweise werden gelöscht. Nimm auch ausgehängte Zettel wieder ab.",
                             "Photo, details and tips are deleted. Please also take down posted flyers."))
        }
        .confirmationDialog(featureText("Suche melden?", "Report search?"), isPresented: $confirmReport, titleVisibility: .visible) {
            Button(featureText("Melden", "Report"), role: .destructive) {
                Task { await run { try await repository.report(searchId) } }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Bei Missbrauch, falschen Angaben oder Angriffen auf Personen. Du siehst die Suche danach nicht mehr.",
                             "For abuse, false claims or attacks on people. You will no longer see this search."))
        }
        .toast($toast, isError: false)
    }

    private func content(_ detail: VehicleSearchDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                if let photo = detail.photo {
                    Image(uiImage: photo).resizable().scaledToFit()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                        .padding(.horizontal, RVSpacing.l)
                }
                RVGroup {
                    fact(detail.summary.stolen ? featureText("Gestohlen, zuletzt gesehen", "Stolen, last seen") : featureText("Verloren, zuletzt gesehen", "Lost, last seen"),
                         detail.summary.lastSeenAt.formatted(date: .abbreviated, time: .shortened) + " · " + detail.summary.place)
                    if !detail.details.isEmpty { RVDivider(); fact(featureText("Erkennbar an", "Recognisable by"), detail.details) }
                    if !detail.frameLast4.isEmpty { RVDivider(); fact(featureText("Rahmennummer endet auf", "Frame number ends with"), detail.frameLast4) }
                    if detail.mine && !detail.policeReference.isEmpty {
                        RVDivider(); fact(featureText("Aktenzeichen (nur du)", "Police reference (only you)"), detail.policeReference)
                    } else if detail.policeReported {
                        RVDivider(); fact(featureText("Polizei", "Police"), featureText("Anzeige erstattet", "Reported to police"))
                    }
                }
                Text(featureText("Nicht selbst eingreifen. Bei Verdacht die Polizei rufen: 110.",
                                 "Do not intervene yourself. If you suspect something, call the police: 110."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l + RVSpacing.xs)

                if detail.hidden {
                    Text(featureText("Diese Suche wurde mehrfach gemeldet und wird geprüft.", "This search was reported several times and is under review."))
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.error).padding(.horizontal, RVSpacing.l + RVSpacing.xs)
                }

                actions(detail)
                if detail.mine { hints(detail) }
            }
            .padding(.vertical, RVSpacing.m)
            .padding(.bottom, 90)
        }
        .refreshable { await load() }
    }

    @ViewBuilder private func actions(_ detail: VehicleSearchDetail) -> some View {
        VStack(spacing: RVSpacing.s) {
            if !detail.mine && !detail.hidden {
                Button { showHint = true } label: {
                    Text(featureText("Ich habe es gesehen", "I have seen it"))
                        .font(.headline).foregroundColor(AppColor.onBrand)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(AppColor.brandGradient, in: Capsule())
                }
                .buttonStyle(RVPressStyle())
            }
            if !detail.hidden {
                RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Teilen & drucken", "Share & print"))) { showShare = true }
            }
            if detail.mine {
                RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Wiedergefunden / Suche beenden", "Found / end search")),
                                         isEnabled: !busy, isDestructive: true) { confirmEnd = true }
            } else if detail.hidden {
                // Nur Admin und Moderatoren bekommen ausgeblendete fremde Suchen überhaupt zu sehen.
                RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Wieder freigeben", "Restore")), isEnabled: !busy) {
                    Task { await run { try await repository.moderate(searchId, remove: false) } }
                }
                RidiverseSecondaryButton(title: LocalizedStringKey(featureText("Suche löschen", "Delete search")), isEnabled: !busy, isDestructive: true) {
                    Task { await run { try await repository.moderate(searchId, remove: true) } }
                }
            } else {
                Button(featureText("Suche melden", "Report search")) { confirmReport = true }
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(.top, RVSpacing.xs)
            }
        }
        .padding(.horizontal, RVSpacing.l)
    }

    @ViewBuilder private func hints(_ detail: VehicleSearchDetail) -> some View {
        RVSectionHeader(title: featureText("Hinweise an dich", "Tips for you"))
        if detail.hints.isEmpty {
            Text(featureText("Noch keine Hinweise.", "No tips yet."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).padding(.horizontal, RVSpacing.l + RVSpacing.xs)
        } else {
            RVGroup {
                ForEach(detail.hints) { hint in
                    HStack(alignment: .top, spacing: RVSpacing.m) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hint.text).font(.body).foregroundColor(AppColor.textPrimary).textSelection(.enabled)
                            Text((hint.senderName.map { "@\($0)" } ?? featureText("Ohne App", "Without app")) + " · "
                                 + hint.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundColor(AppColor.textSecondary)
                        }
                        Spacer(minLength: RVSpacing.s)
                        Button {
                            Task {
                                do { try await repository.deleteHint(searchId, hintId: hint.id); await load() }
                                catch { toast = error.localizedDescription }
                            }
                        } label: { Image(systemName: "trash").foregroundColor(AppColor.textSecondary).frame(width: 34, height: 34) }
                            .accessibilityLabel(featureText("Hinweis löschen", "Delete tip"))
                    }
                    .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                    if hint.id != detail.hints.last?.id { RVDivider() }
                }
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundColor(AppColor.textSecondary)
            Text(value).font(.body).foregroundColor(AppColor.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
    }

    private func load() async {
        loadError = nil
        do { detail = try await repository.detail(searchId) }
        catch { if detail == nil { loadError = error.localizedDescription } else { toast = error.localizedDescription } }
    }

    /// Aktion ausführen und bei Erfolg zur Liste zurück.
    private func run(_ action: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do {
            try await action()
            onChanged()
            dismiss()
        } catch {
            toast = error.localizedDescription
        }
    }
}

@MainActor
private struct VehicleSearchHintSheet: View {
    let searchId: String
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(featureText("Wo und wann hast du es gesehen?", "Where and when did you see it?"), text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text(featureText("Nur der Besitzer liest den Hinweis und sieht deinen Nutzernamen. Bitte niemanden selbst ansprechen.",
                                     "Only the owner reads the tip and sees your username. Please do not confront anyone."))
                }
            }
            .navigationTitle(featureText("Hinweis geben", "Send a tip"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending { ProgressView() }
                    else {
                        Button(featureText("Senden", "Send")) { Task { await send() } }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 5)
                    }
                }
            }
            .toast($toast, isError: true)
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await VehicleSearchRepository().sendHint(searchId, text: String(text.prefix(500)))
            onSent()
            dismiss()
        } catch {
            toast = error.localizedDescription
        }
    }
}
