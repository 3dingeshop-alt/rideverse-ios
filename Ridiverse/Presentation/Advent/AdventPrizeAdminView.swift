import SwiftUI
import PhotosUI

/// Admin: Preise der Verlosungen pflegen (Titel und Foto je Platz) und Gewinner ziehen. Nur für den Admin sichtbar.
/// Der Server prüft die Admin-Rolle bei jedem Aufruf (`setAdventPrize`, `drawAdventWinner`); die Ziehung wählt zufällig aus dem Lostopf
/// (jedes Los zählt), schließt Admin, gesperrte Konten und frühere Gewinner aus, benachrichtigt den Gewinner und legt einen
/// angenommenen, rot markierten Chat mit dem Admin an. Spiegel gibt es auf Android noch nicht.
struct AdventPrizeAdminView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state: AdventState?
    @State private var titles: [String: String] = [:]
    @State private var picks: [String: PhotosPickerItem] = [:]
    @State private var busyKey: String?
    @State private var info: String?
    @State private var confirmDraw: String?
    private let repository = AdventRepository.shared

    private static let slots: [(key: String, de: String, en: String)] = [
        ("advent1", "1. Advent (29. Nov.)", "1st Advent (29 Nov)"),
        ("advent2", "2. Advent (6. Dez.)", "2nd Advent (6 Dec)"),
        ("advent3", "3. Advent (13. Dez.)", "3rd Advent (13 Dec)"),
        ("advent4", "4. Advent (20. Dez.)", "4th Advent (20 Dec)"),
        ("xmas1", "Heiligabend – Preis 1", "Christmas Eve – prize 1"),
        ("xmas2", "Heiligabend – Preis 2", "Christmas Eve – prize 2"),
    ]

    var body: some View {
        NavigationStack {
            List {
                if let info { Section { Text(info).font(.footnote) } }
                ForEach(Self.slots, id: \.key) { slot in
                    Section(featureText(slot.de, slot.en)) {
                        let saved = state?.prizes.first { $0.key == slot.key }
                        TextField(featureText("Titel des Preises", "Prize title"), text: Binding(get: { titles[slot.key] ?? saved?.title ?? "" }, set: { titles[slot.key] = String($0.prefix(80)) }))
                        if let url = saved?.imageUrl.flatMap(URL.init(string:)) {
                            CachedAsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() } else { Color.gray.opacity(0.2) }
                            }
                            .frame(height: 120).frame(maxWidth: .infinity).clipped().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).allowsHitTesting(false)
                        }
                        PhotosPicker(selection: Binding(get: { picks[slot.key] }, set: { picks[slot.key] = $0 }), matching: .images) {
                            Label(picks[slot.key] == nil ? featureText("Foto wählen", "Choose photo") : featureText("Foto gewählt", "Photo chosen"), systemImage: "photo")
                        }
                        Button(featureText("Speichern", "Save")) { Task { await save(slot.key) } }
                            .disabled(busyKey != nil || (titles[slot.key] ?? saved?.title ?? "").trimmingCharacters(in: .whitespaces).count < 2)
                        Button(featureText("Gewinner ziehen", "Draw winner"), role: .destructive) { confirmDraw = slot.key }
                            .disabled(busyKey != nil || saved == nil)
                        PrizeSlotExtras(prize: saved) { Task { await load() } }
                    }
                }
            }
            .navigationTitle(featureText("Preise & Ziehung", "Prizes & draw"))
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button(featureText("Fertig", "Done")) { dismiss() } } }
            .task { await load() }
            .alert(featureText("Gewinner jetzt ziehen?", "Draw the winner now?"), isPresented: Binding(get: { confirmDraw != nil }, set: { if !$0 { confirmDraw = nil } })) {
                Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
                Button(featureText("Ziehen", "Draw"), role: .destructive) { if let key = confirmDraw { Task { await draw(key) } } }
            } message: {
                Text(featureText("Der Gewinner wird zufällig aus dem Lostopf gewählt, per Push benachrichtigt und erhält einen Chat mit dir. Das lässt sich nicht rückgängig machen.", "The winner is picked at random from the pot, notified by push and gets a chat with you. This can't be undone."))
            }
        }
    }

    private func load() async {
        state = try? await repository.state()
    }

    private func save(_ key: String) async {
        busyKey = key
        defer { busyKey = nil }
        let saved = state?.prizes.first { $0.key == key }
        let title = (titles[key] ?? saved?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var jpeg: Data?
        if let item = picks[key] {
            guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let prepared = CreatePostSheet.downscaledJPEG(image, maxDimension: 1400), prepared.count <= 1_400_000 else {
                info = featureText("Das Foto konnte nicht verarbeitet werden.", "The photo couldn't be processed.")
                return
            }
            jpeg = prepared
        }
        do {
            try await repository.setPrize(key: key, title: title, jpeg: jpeg)
            picks[key] = nil
            info = featureText("Gespeichert.", "Saved.")
            await load()
        } catch { info = featureText("Speichern hat nicht geklappt.", "Saving failed.") }
    }

    private func draw(_ key: String) async {
        busyKey = key
        defer { busyKey = nil }
        do {
            let result = try await repository.draw(key: key)
            info = featureText("Gewinner: \(result.winner) (aus \(result.participants) Teilnehmern). \(result.notified ? "Push gesendet." : "Push konnte nicht gesendet werden – Chat wurde trotzdem angelegt.")",
                               "Winner: \(result.winner) (out of \(result.participants) participants). \(result.notified ? "Push sent." : "Push could not be sent – the chat was created anyway.")")
        } catch let error as AdventError {
            info = error.reason == nil ? featureText("Ziehen hat nicht geklappt (kein Preis, schon gezogen oder kein gültiger Teilnehmer).", "Drawing failed (no prize, already drawn or no valid participant).") : error.reason
        } catch { info = featureText("Ziehen hat nicht geklappt.", "Drawing failed.") }
    }
}
