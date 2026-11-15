import SwiftUI
import PhotosUI

@MainActor
final class AiWishViewModel: ObservableObject {
    @Published var status: AiStatus?
    @Published var loading = true
    @Published var sending = false
    @Published var images: [Data] = []
    @Published var result: AiWishResult?
    /// Offene Rückfrage der KI (aus dem Serverstatus oder der letzten Antwort) und Zähler „Nachricht x von y“.
    @Published var followUp: String?
    @Published var round = 0
    @Published var maxMessages = 5
    @Published var error: String?

    private let repository = AiRepository.shared

    func refresh() async {
        do {
            let fresh = try await repository.status()
            status = fresh
            followUp = fresh.wishFollowUp
            round = fresh.wishRound
            maxMessages = fresh.wishMaxMessages
        } catch { self.error = error.aiMessage }
        loading = false
    }

    func addImages(_ items: [Data]) {
        images = Array((images + items).prefix(status?.wishMaxImages ?? 2))
    }

    func submit(_ text: String) async {
        guard !sending else { return }
        sending = true
        error = nil
        let encoded = images.compactMap { AiImageEncoder.encode($0) }
        if encoded.count != images.count {
            sending = false
            error = featureText("Ein Bild konnte nicht gelesen werden.", "One image could not be read.")
            return
        }
        do {
            let reply = try await repository.submitWish(text: text.trimmingCharacters(in: .whitespacesAndNewlines), images: encoded, followUp: followUp != nil)
            // Rückfrage der KI: Vorschlag bleibt offen, kein Endergebnis. Sonst ist die Bewertung endgültig.
            if let question = reply.followUp { followUp = question; round = reply.round; maxMessages = reply.maxMessages }
            else { result = reply; followUp = nil }
            images = []
        } catch { self.error = error.aiMessage }
        sending = false
        await refresh()
    }
}

/// „Vorschlag der Woche“: einmal pro Kalenderwoche Idee, Fehler oder Frage genau beschreiben (bis zu 2 Screenshots).
/// Die KI bewertet, wie hilfreich die Beschreibung ist; bei guter Bewertung gibt es befristet Plus. Entscheidung und Zeitraum legt der Server fest.
/// Gleiche Aufteilung wie Android `AiWishScreen`. Erreichbar für alle Nutzer über „Hilfe & Über RideVerse“.
struct AiWishView: View {
    @StateObject private var vm = AiWishViewModel()
    @State private var text = ""
    @State private var picked: [PhotosPickerItem] = []

    private func day(_ epochMillis: Double) -> String {
        DateFormatter.localizedString(from: Date(timeIntervalSince1970: epochMillis / 1000), dateStyle: .medium, timeStyle: .none)
    }

    var body: some View {
        let status = vm.status
        let minChars = status?.wishMinChars ?? 60
        let maxChars = status?.wishMaxChars ?? 1500
        let maxImages = status?.wishMaxImages ?? 2
        let canSend = status?.wishAvailable == true && text.trimmingCharacters(in: .whitespacesAndNewlines).count >= minChars && !vm.sending
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if vm.sending || vm.loading { ProgressView().progressViewStyle(.linear).tint(AppColor.accent) }
                if vm.result == nil, let question = vm.followUp {
                    // Claude hat nachgefragt: Frage zeigen, kurze Antwort erlauben. Nach der letzten Nachricht wird bewertet.
                    VStack(alignment: .leading, spacing: 8) {
                        Text(featureText("Eine Rückfrage zu deinem Vorschlag", "A follow-up question about your suggestion")).font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
                        Text(question).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Nachricht \(vm.round + 1) von \(vm.maxMessages)", "Message \(vm.round + 1) of \(vm.maxMessages)")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                    .padding(RVSpacing.l).frame(maxWidth: .infinity, alignment: .leading)
                    .rvCard(padding: 0)
                    TextField(featureText("Deine Antwort …", "Your answer …"), text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .foregroundColor(AppColor.textPrimary)
                        .padding(14)
                        .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                        .onChange(of: text) { value in if value.count > maxChars { text = String(value.prefix(maxChars)) } }
                    if let error = vm.error { Text(error).font(.footnote).foregroundColor(AppColor.error).onTapGesture { vm.error = nil } }
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Antworten", "Reply")), isLoading: vm.sending, isEnabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.sending) {
                        let answer = text
                        text = ""
                        Task { await vm.submit(answer) }
                    }
                } else if let result = vm.result {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(result.pending ? featureText("Danke – das klingt hilfreich!", "Thanks – that sounds helpful!") : featureText("Danke für deine Nachricht!", "Thanks for your message!"))
                            .font(.headline).foregroundColor(AppColor.textPrimary)
                        if !result.reply.isEmpty { Text(result.reply).foregroundColor(AppColor.textPrimary) }
                        if result.pending {
                            Text(featureText("Wir prüfen deinen Vorschlag persönlich. Wenn er uns hilft, bekommst du als Dankeschön Plus auf Zeit (ohne Kosten und ohne Abo) und eine Nachricht.", "We review your suggestion personally. If it helps us, you get time-limited Plus as a thank-you (no cost, no subscription) and a notification."))
                                .font(.callout).foregroundColor(AppColor.accent)
                        }
                        Text(featureText("Nächster Versuch: ab \(day(result.nextAt))", "Next attempt: from \(day(result.nextAt))")).font(.footnote).foregroundColor(AppColor.textSecondary)
                    }
                    .padding(RVSpacing.l).frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Text(featureText("Beschreibe möglichst genau, was dir in RideVerse fehlt, was nicht funktioniert oder was du wissen möchtest. Je klarer der Grund und der Nutzen, desto hilfreicher ist es für uns. Hilfreiche Vorschläge belohnen wir mit Plus auf Zeit.", "Describe as precisely as you can what RideVerse is missing, what does not work or what you want to know. The clearer the reason and benefit, the more helpful it is. Helpful suggestions earn you time-limited Plus."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary)
                    if let status, !status.wishAvailable {
                        Text(status.available
                             ? featureText("Diese Woche hast du deinen Versuch genutzt. Nächster Versuch: ab \(day(status.wishNextAt ?? 0))", "You used this week's attempt. Next attempt: from \(day(status.wishNextAt ?? 0))")
                             : featureText("Diese Funktion ist noch nicht verfügbar. Sie startet mit einem der nächsten Updates.", "This feature is not available yet. It starts with one of the next updates."))
                            .font(.callout).foregroundColor(AppColor.accent)
                    }
                    TextField(featureText("Dein Grund, genau beschrieben …", "Your reason, described in detail …"), text: $text, axis: .vertical)
                        .lineLimit(6...12)
                        .foregroundColor(AppColor.textPrimary)
                        .disabled(status?.wishAvailable != true)
                        .padding(14)
                        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onChange(of: text) { value in if value.count > maxChars { text = String(value.prefix(maxChars)) } }
                    Text("\(text.trimmingCharacters(in: .whitespacesAndNewlines).count) / \(maxChars) · \(featureText("mindestens", "at least")) \(minChars)").font(.caption).foregroundColor(AppColor.textSecondary)
                    HStack(spacing: RVSpacing.s) {
                        ForEach(Array(vm.images.enumerated()), id: \.offset) { index, data in
                            if let image = UIImage(data: data) {
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    Button { vm.images.remove(at: index) } label: { Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.accent).background(Circle().fill(AppColor.onBrand)) }
                                }
                            }
                        }
                        if vm.images.count < maxImages && status?.wishAvailable == true {
                            PhotosPicker(selection: $picked, maxSelectionCount: maxImages - vm.images.count, matching: .images) {
                                HStack(spacing: 6) {
                                    Image(systemName: "photo.badge.plus").foregroundColor(AppColor.accent)
                                    Text(featureText("Screenshot (max. \(maxImages))", "Screenshot (max. \(maxImages))")).font(.footnote).foregroundColor(AppColor.textPrimary)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    if let error = vm.error { Text(error).font(.footnote).foregroundColor(AppColor.error).onTapGesture { vm.error = nil } }
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Abschicken", "Send")), isLoading: vm.sending, isEnabled: canSend) { Task { await vm.submit(text) } }
                    Text(featureText("Pro Kalenderwoche ein Versuch. Dein Text und die Screenshots werden zur Auswertung an unseren KI-Dienst (Anthropic) gesendet; Screenshots werden nicht gespeichert, der Text höchstens 90 Tage. Bitte keine Passwörter, Namen Dritter oder Gesundheitsdaten schicken.", "One attempt per calendar week. Your text and screenshots are sent to our AI provider (Anthropic) for evaluation; screenshots are not stored, the text for 90 days at most. Please do not send passwords, third parties' names or health data."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Vorschlag der Woche", "Suggestion of the week"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.refresh() }
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            Task {
                var loaded: [Data] = []
                for item in items { if let data = try? await item.loadTransferable(type: Data.self) { loaded.append(data) } }
                vm.addImages(loaded)
                picked = []
            }
        }
    }
}
