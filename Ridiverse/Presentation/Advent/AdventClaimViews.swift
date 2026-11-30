import SwiftUI
import PhotosUI

/// Gewinn annehmen/weitergeben (Gewinner) und Preis-Zusätze mit KI-Briefing (Admin). Der Server entscheidet Frist, Neuziehung und
/// Antworten (`advent-claims.js`); die App zeigt Zustand und Knöpfe. Spiegel zu Android `AdventClaimUi`.

/// Karten für eigene Gewinne: offene (annehmen oder weitergeben) und angenommene (Hinweis).
struct WinClaimSection: View {
    let wins: [AdventWin]
    let clockOffset: TimeInterval
    let onChanged: () -> Void

    var body: some View {
        let active = wins.filter { $0.status == "open" || $0.status == "accepted" }
        if !active.isEmpty {
            VStack(spacing: 8) {
                ForEach(active) { WinClaimCard(win: $0, clockOffset: clockOffset, onChanged: onChanged) }
            }
        }
    }
}

private struct WinClaimCard: View {
    let win: AdventWin
    let clockOffset: TimeInterval
    let onChanged: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var busy = false
    @State private var info: String?
    @State private var showAddress = false
    @State private var confirmPass = false

    private var remaining: String? {
        guard let deadline = win.claimDeadline else { return nil }
        let left = deadline.timeIntervalSince1970 - (Date().timeIntervalSince1970 + clockOffset)
        if left <= 0 { return featureText("Die Frist ist abgelaufen.", "The deadline has passed.") }
        let hours = Int(left / 3600)
        return hours >= 1 ? featureText("Noch \(hours) Std. Zeit", "\(hours) h left") : featureText("Weniger als 1 Std. übrig", "Less than 1 h left")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let logo = win.logoUrl.flatMap(URL.init(string:)) {
                    CachedAsyncImage(url: logo) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() } else { Color.clear }
                    }
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(featureText("Du hast gewonnen!", "You won!")).font(.subheadline.weight(.bold)).foregroundColor(AdventColor.gold)
                    Text(win.title).font(.footnote).foregroundColor(AdventColor.snow)
                    if !win.sponsorName.isEmpty {
                        Text(featureText("Von \(win.sponsorName)", "From \(win.sponsorName)")).font(.caption).foregroundColor(AdventColor.snow.opacity(0.75))
                    }
                }
                Spacer(minLength: 0)
            }
            if win.status == "open" {
                if let remaining { Text(remaining).font(.caption.weight(.semibold)).foregroundColor(AdventColor.snow) }
                Text(featureText("Nimm den Gewinn an oder gib ihn weiter. Meldest du dich nicht, geht er nach 48 Stunden an jemand anderen.", "Accept the prize or pass it on. If you don't respond, it goes to someone else after 48 hours."))
                    .font(.caption).foregroundColor(AdventColor.snow.opacity(0.85))
                HStack(spacing: 8) {
                    Button { if win.needsAddress { showAddress = true } else { Task { await respond(accept: true, address: nil) } } } label: {
                        Text(featureText("Gewinn annehmen", "Accept prize")).font(.footnote.weight(.semibold)).foregroundColor(AdventColor.pineDeep)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(AdventColor.gold, in: Capsule())
                    }
                    Button { confirmPass = true } label: {
                        Text(featureText("Weitergeben", "Pass on")).font(.footnote.weight(.semibold)).foregroundColor(AdventColor.snow)
                            .padding(.horizontal, 14).padding(.vertical, 8).overlay(Capsule().stroke(AdventColor.snow.opacity(0.5), lineWidth: 1))
                    }
                }
                .disabled(busy)
            } else {
                Text(featureText("Angenommen. Der Betreiber meldet sich im Chat bei dir.", "Accepted. The organiser will contact you in chat."))
                    .font(.caption).foregroundColor(AdventColor.snow.opacity(0.85))
            }
            if let link = win.linkUrl.flatMap(URL.init(string:)) {
                Button { openURL(link) } label: {
                    Text(featureText("Zum Partner", "Visit partner")).font(.footnote.weight(.semibold)).foregroundColor(AdventColor.gold)
                }
            }
            if let info { Text(info).font(.caption).foregroundColor(AdventColor.snow) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AdventColor.gold.opacity(0.6), lineWidth: 1))
        .sheet(isPresented: $showAddress) {
            AddressSheet(busy: busy) { address in
                Task { await respond(accept: true, address: address); showAddress = false }
            }
        }
        .alert(featureText("Gewinn weitergeben?", "Pass on the prize?"), isPresented: $confirmPass) {
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
            Button(featureText("Weitergeben", "Pass on"), role: .destructive) { Task { await respond(accept: false, address: nil) } }
        } message: {
            Text(featureText("Dann bekommt jemand anderes die Chance. Das lässt sich nicht rückgängig machen.", "Someone else then gets the chance. This can't be undone."))
        }
    }

    private func respond(accept: Bool, address: AdventAddress?) async {
        busy = true
        defer { busy = false }
        do {
            try await AdventRepository.shared.respondWin(key: win.key, accept: accept, address: address)
            info = accept ? featureText("Gewinn angenommen. Danke!", "Prize accepted. Thanks!") : featureText("Weitergegeben. Jemand anderes bekommt die Chance.", "Passed on. Someone else gets the chance.")
            onChanged()
        } catch { info = featureText("Das hat nicht geklappt.", "That didn't work.") }
    }
}

private struct AddressSheet: View {
    let busy: Bool
    let onSend: (AdventAddress) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = AdventAddress()

    private var valid: Bool {
        ![address.name, address.street, address.zip, address.city].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text(featureText("Die Adresse sieht nur der Betreiber und wird nach der Lieferung gelöscht.", "Only the organiser sees the address; it is deleted after delivery."))) {
                    TextField(featureText("Name", "Name"), text: Binding(get: { address.name }, set: { address.name = String($0.prefix(80)) }))
                    TextField(featureText("Straße und Nr.", "Street and no."), text: Binding(get: { address.street }, set: { address.street = String($0.prefix(120)) }))
                    TextField(featureText("PLZ", "ZIP"), text: Binding(get: { address.zip }, set: { address.zip = String($0.prefix(12)) }))
                    TextField(featureText("Ort", "City"), text: Binding(get: { address.city }, set: { address.city = String($0.prefix(80)) }))
                    TextField(featureText("Land", "Country"), text: Binding(get: { address.country }, set: { address.country = String($0.prefix(60)) }))
                    TextField(featureText("Hinweis (optional)", "Note (optional)"), text: Binding(get: { address.note }, set: { address.note = String($0.prefix(300)) }))
                }
            }
            .navigationTitle(featureText("Wohin soll der Gewinn?", "Where should the prize go?"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Annehmen", "Accept")) { onSend(address) }.disabled(busy || !valid)
                }
            }
        }
    }
}

/// Admin: Partner-Angaben, KI-Fragen zum Preis, Stand des Gewinns mit Adresse und KI-Entwurf – je Preis-Platz unter den Grundfeldern.
struct PrizeSlotExtras: View {
    let prize: AdventPrize?
    let onChanged: () -> Void
    @State private var sponsor = ""
    @State private var link = ""
    @State private var needsAddress = true
    @State private var autoReply = false
    @State private var logoPick: PhotosPickerItem?
    @State private var questions: [String] = []
    @State private var answers: [String] = []
    @State private var details: AdventWinDetails?
    @State private var draft = ""
    @State private var busy = false
    @State private var info: String?
    private let repository = AdventRepository.shared

    var body: some View {
        if let prize {
            Group {
                Text(featureText("Partner & Sponsor (optional)", "Partner & sponsor (optional)")).font(.footnote.weight(.semibold))
                TextField(featureText("Name des Partners", "Partner name"), text: $sponsor)
                TextField("https://…", text: $link).textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                PhotosPicker(selection: $logoPick, matching: .images) {
                    Label(logoPick == nil ? featureText("Logo wählen", "Choose logo") : featureText("Logo gewählt", "Logo chosen"), systemImage: "photo")
                }
                Toggle(featureText("Gewinner braucht eine Adresse", "Winner needs an address"), isOn: $needsAddress)
                Toggle(featureText("KI antwortet im Chat selbst (sonst nur Entwurf)", "AI replies in chat itself (otherwise draft only)"), isOn: $autoReply)
                Button(featureText("Partner-Angaben speichern", "Save partner details")) { Task { await saveExtras(prize) } }.disabled(busy)

                Text(featureText("KI-Briefing zum Preis", "AI briefing for this prize")).font(.footnote.weight(.semibold))
                Text(featureText("Die KI fragt dich einmal nach Versand, Fristen und Bedingungen. Danach weiß sie, was sie dem Gewinner antworten darf.", "The AI asks you once about shipping, deadlines and conditions. Afterwards it knows what it may tell the winner."))
                    .font(.caption).foregroundColor(.secondary)
                if questions.isEmpty {
                    Button(featureText("KI-Fragen stellen lassen", "Let the AI ask questions")) { Task { await askQuestions(prize.key) } }.disabled(busy)
                } else {
                    ForEach(questions.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(questions[i]).font(.caption).foregroundColor(.secondary)
                            TextField(featureText("Antwort", "Answer"), text: Binding(get: { answers.indices.contains(i) ? answers[i] : "" }, set: { if answers.indices.contains(i) { answers[i] = String($0.prefix(600)) } }), axis: .vertical)
                        }
                    }
                    Button(featureText("Briefing speichern", "Save briefing")) { Task { await saveBriefing(prize.key) } }
                        .disabled(busy || !answers.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                }

                Text(featureText("Stand des Gewinns", "Prize status")).font(.footnote.weight(.semibold))
                Button(featureText("Stand laden", "Load status")) { Task { await loadDetails(prize.key) } }.disabled(busy)
                if let details, details.drawn {
                    Text(featureText("Gewinner: \(details.winnerName) · Versuch \(details.attempt) · Status: \(statusDe(details.status))", "Winner: \(details.winnerName) · attempt \(details.attempt) · status: \(details.status)")).font(.caption)
                    if let a = details.address {
                        Text("\(a.name)\n\(a.street)\n\(a.zip) \(a.city)" + (a.country.isEmpty ? "" : "\n\(a.country)") + (a.note.isEmpty ? "" : "\n\(a.note)")).font(.footnote)
                    }
                    if details.draft != nil {
                        Text(details.draftNeedsYou ? featureText("KI-Entwurf – die KI ist unsicher, bitte prüfen:", "AI draft – the AI is unsure, please check:") : featureText("KI-Entwurf zur Freigabe:", "AI draft awaiting approval:"))
                            .font(.caption.weight(.semibold)).foregroundColor(details.draftNeedsYou ? .red : .primary)
                        TextField("", text: $draft, axis: .vertical)
                        Button(featureText("Senden", "Send")) { Task { await send(prize.key) } }.disabled(busy || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if details.status == "accepted" {
                        Button(featureText("Geliefert (Adresse löschen)", "Delivered (delete address)")) { Task { await delivered(prize.key) } }.disabled(busy)
                    }
                    if details.status == "open" || details.status == "expired" {
                        Button(featureText("Jetzt weiter auslosen", "Draw next winner now"), role: .destructive) { Task { await redraw(prize.key) } }.disabled(busy)
                    }
                }
                if let info { Text(info).font(.footnote) }
            }
            .onAppear { sponsor = prize.sponsorName; link = prize.linkUrl ?? ""; needsAddress = prize.needsAddress; autoReply = prize.autoReply }
        } else {
            Text(featureText("Speichere zuerst den Preis, dann gibt es Partner-Angaben und die KI-Fragen.", "Save the prize first, then partner details and the AI questions appear."))
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func statusDe(_ status: String) -> String {
        switch status {
        case "open": return "wartet auf Antwort"
        case "accepted": return "angenommen"
        case "done": return "erledigt"
        case "expired": return "verfallen"
        default: return status
        }
    }

    private func perform(_ failure: String, _ failureEn: String, _ block: () async throws -> String?) async {
        busy = true
        defer { busy = false }
        do { info = try await block() } catch { info = featureText(failure, failureEn) }
    }

    private func saveExtras(_ prize: AdventPrize) async {
        await perform("Speichern hat nicht geklappt.", "Saving failed.") {
            var logo: Data?
            if let logoPick {
                guard let data = try? await logoPick.loadTransferable(type: Data.self), data.count <= 600_000 else {
                    return featureText("Das Logo ist zu groß (höchstens 600 KB, PNG oder JPEG).", "The logo is too large (600 KB max, PNG or JPEG).")
                }
                logo = data
            }
            try await repository.setPrize(key: prize.key, title: prize.title, jpeg: nil, sponsorName: sponsor.trimmingCharacters(in: .whitespaces), linkUrl: link.trimmingCharacters(in: .whitespaces), logo: logo, needsAddress: needsAddress, autoReply: autoReply)
            logoPick = nil
            onChanged()
            return featureText("Gespeichert.", "Saved.")
        }
    }

    private func askQuestions(_ key: String) async {
        await perform("Die KI ist gerade nicht erreichbar.", "The AI is unavailable right now.") {
            questions = try await repository.prizeQuestions(key: key)
            answers = Array(repeating: "", count: questions.count)
            return nil
        }
    }

    private func saveBriefing(_ key: String) async {
        await perform("Speichern hat nicht geklappt.", "Saving failed.") {
            let rows = zip(questions, answers).filter { !$0.1.trimmingCharacters(in: .whitespaces).isEmpty }.map { (q: $0.0, a: $0.1) }
            try await repository.saveBriefing(key: key, answers: rows)
            questions = []
            answers = []
            onChanged()
            return featureText("Briefing gespeichert. Die KI nutzt es für Antworten im Gewinner-Chat.", "Briefing saved. The AI uses it for replies in the winner chat.")
        }
    }

    private func loadDetails(_ key: String) async {
        await perform("Stand konnte nicht geladen werden.", "Could not load the status.") {
            let loaded = try await repository.winDetails(key: key)
            details = loaded
            draft = loaded.draft ?? ""
            return nil
        }
    }

    private func send(_ key: String) async {
        await perform("Senden hat nicht geklappt.", "Sending failed.") {
            try await repository.sendDraft(key: key, text: draft)
            details = try await repository.winDetails(key: key)
            return featureText("Antwort gesendet.", "Reply sent.")
        }
    }

    private func delivered(_ key: String) async {
        await perform("Das hat nicht geklappt.", "That didn't work.") {
            try await repository.confirmDelivered(key: key)
            details = try await repository.winDetails(key: key)
            return featureText("Erledigt, die Adresse wurde gelöscht.", "Done, the address was deleted.")
        }
    }

    private func redraw(_ key: String) async {
        await perform("Neuziehung hat nicht geklappt (kein weiterer Teilnehmer oder schon angenommen).", "Redraw failed (no other participant or already accepted).") {
            let result = try await repository.redraw(key: key)
            details = try await repository.winDetails(key: key)
            onChanged()
            return featureText("Neuer Gewinner: \(result.winner). \(result.notified ? "Push gesendet." : "Push konnte nicht gesendet werden.")", "New winner: \(result.winner). \(result.notified ? "Push sent." : "Push could not be sent.")")
        }
    }
}
