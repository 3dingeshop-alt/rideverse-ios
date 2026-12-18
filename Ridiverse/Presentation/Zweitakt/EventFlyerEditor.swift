import SwiftUI
import PhotosUI
import FirebaseFunctions

/// Flyer zum Termin gestalten: Design, Farbe, Foto, Text; dann als PDF oder Bild teilen.
struct EventFlyerEditor: View {
    let event: ZweitaktEvent
    @Environment(\.dismiss) private var dismiss
    @State private var design = FlyerDesign.plakat
    @State private var color = Self.colors[0]
    @State private var title = ""
    @State private var note = ""
    @State private var photo: UIImage?
    @State private var item: PhotosPickerItem?
    @State private var shareURL: URL?
    @State private var message: String?

    static let colors: [Color] = [
        Color(red: 0.83, green: 0.18, blue: 0.14), Color(red: 0.95, green: 0.49, blue: 0.05), Color(red: 0.10, green: 0.36, blue: 0.75),
        Color(red: 0.09, green: 0.47, blue: 0.30), Color(red: 0.42, green: 0.17, blue: 0.62), Color(red: 0.12, green: 0.12, blue: 0.14),
    ]

    private var page: FlyerPage {
        let link = event.eventUrl ?? ZweitaktFetcher.eventPageURL(eventId: event.id)?.absoluteString ?? ZweitaktFetcher.pageURL.absoluteString
        let place = [event.adresse, [event.plz, event.ort].filter { !$0.isEmpty }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n")
        return FlyerPage(design: design, color: color,
                         content: FlyerContent(title: title, date: event.detailDateText, place: place, note: note, link: link), photo: photo)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: RVSpacing.l) {
                    page.scaleEffect(0.5).frame(width: FlyerPage.size.width * 0.5, height: FlyerPage.size.height * 0.5)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.s))
                        .accessibilityLabel(featureText("Vorschau des Flyers", "Flyer preview"))
                    Picker(featureText("Design", "Design"), selection: $design) {
                        ForEach(FlyerDesign.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                    HStack(spacing: RVSpacing.m) {
                        ForEach(Self.colors.indices, id: \.self) { index in
                            Button { color = Self.colors[index] } label: {
                                Circle().fill(Self.colors[index]).frame(width: 36, height: 36)
                                    .overlay(Circle().stroke(AppColor.textPrimary, lineWidth: color == Self.colors[index] ? 3 : 0))
                            }.accessibilityLabel(featureText("Farbe \(index + 1)", "Colour \(index + 1)"))
                        }
                    }
                    photoChoice
                    TextField(featureText("Überschrift", "Headline"), text: $title).textFieldStyle(.roundedBorder)
                    TextField(featureText("Zusatztext, z. B. Programm (optional)", "Extra text, e.g. programme (optional)"), text: $note, axis: .vertical)
                        .lineLimit(2...5).textFieldStyle(.roundedBorder)
                    HStack(spacing: RVSpacing.s) {
                        Button(featureText("Als PDF", "As PDF")) { export(FlyerExport.pdf(page)) }.buttonStyle(SafetyPrimaryStyle())
                        Button(featureText("Als Bild", "As image")) { export(FlyerExport.image(page)) }.buttonStyle(SafetyPrimaryStyle())
                    }
                }.padding(RVSpacing.l)
            }
            .background(AppColor.background.ignoresSafeArea()).foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Flyer erstellen", "Create flyer")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
            .task {
                if title.isEmpty { title = event.name }
                if photo == nil, let first = event.photoList.first { await load(first.url) }
            }
            .onChange(of: item) { picked in
                Task { if let data = try? await picked?.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image } }
            }
            .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
                if let shareURL { FlyerShareSheet(url: shareURL) }
            }
            .toast($message)
        }
    }

    private var photoChoice: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button { photo = nil } label: { tile { Image(systemName: "nosign") } }.accessibilityLabel(featureText("Ohne Foto", "No photo"))
                PhotosPicker(selection: $item, matching: .images) { tile { Image(systemName: "photo.badge.plus") } }
                    .accessibilityLabel(featureText("Eigenes Foto", "Own photo"))
                ForEach(event.photoList, id: \.url) { entry in
                    if let url = URL(string: entry.vorschauUrl) {
                        Button { Task { await load(entry.url) } } label: {
                            CachedAsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceRaised }
                            }.frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: RVRadius.s))
                        }.accessibilityLabel(featureText("Foto vom Termin", "Event photo"))
                    }
                }
            }
        }
    }

    private func tile<Icon: View>(@ViewBuilder _ icon: () -> Icon) -> some View {
        icon().font(.title3).frame(width: 62, height: 62).background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.s))
    }

    /// Das Foto muss vor dem Ausgeben geladen sein, ein nachladendes Bild käme nicht mit ins PDF.
    private func load(_ address: String) async {
        guard let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return }
        photo = image
    }

    private func export(_ url: URL?) {
        if let url { shareURL = url } else { message = featureText("Der Flyer konnte nicht erstellt werden.", "The flyer could not be created.") }
    }
}

private struct FlyerShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Drei Punkte am Termin: nur Veranstalter (und der Zweitaktkalender) sehen „Flyer erstellen“.
struct EventOrganizerMenu: ViewModifier {
    let event: ZweitaktEvent
    @State private var flyer = false
    @State private var manage = false
    @State private var showFlyer = false
    @State private var askOrganizer = false
    @State private var username = ""
    @State private var organizers: [[String: Any]] = []
    @State private var message: String?
    private let functions = Functions.functions(region: "europe-west3")

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if flyer {
                        Menu {
                            Button { showFlyer = true } label: { Label(featureText("Flyer erstellen (PDF)", "Create flyer (PDF)"), systemImage: "doc.richtext") }
                            if manage {
                                Button { username = ""; askOrganizer = true } label: { Label(featureText("Veranstalter freischalten", "Add organiser"), systemImage: "person.badge.plus") }
                                ForEach(organizers.indices, id: \.self) { index in
                                    let row = organizers[index]
                                    Button(role: .destructive) { Task { await setOrganizer(["uid": row.featureString("uid"), "enabled": false]) } } label: {
                                        Label(featureText("Entfernen: @", "Remove: @") + row.featureString("username"), systemImage: "person.badge.minus")
                                    }
                                }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel(featureText("Mehr", "More"))
                    }
                }
            }
            .task { await loadRights() }
            .sheet(isPresented: $showFlyer) { EventFlyerEditor(event: event) }
            .alert(featureText("Veranstalter freischalten", "Add organiser"), isPresented: $askOrganizer) {
                TextField(featureText("Nutzername", "Username"), text: $username).textInputAutocapitalization(.never)
                Button(featureText("Freischalten", "Add")) { Task { await setOrganizer(["username": username, "enabled": true]) } }
                Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
            }
            .toast($message)
    }

    private func loadRights() async {
        guard let data = try? await functions.httpsCallable("getEventRights").call(["eventId": event.id]).data as? [String: Any] else { return }
        flyer = data.featureBool("flyer")
        manage = data.featureBool("manage")
        organizers = data.featureRows("organizers")
    }

    private func setOrganizer(_ values: [String: Any]) async {
        var data = values
        data["eventId"] = event.id
        do {
            _ = try await functions.httpsCallable("setEventOrganizer").call(data)
            message = featureText("Gespeichert.", "Saved.")
            await loadRights()
        } catch { message = error.localizedDescription }
    }
}
