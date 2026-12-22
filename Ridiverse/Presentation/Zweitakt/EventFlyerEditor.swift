import SwiftUI
import PhotosUI

/// Flyer zum Termin gestalten: Design, Farbe, Foto (aus dem Kalender oder eigenes Bild), Text; das Bild landet in der Galerie.
struct EventFlyerEditor: View {
    let event: ZweitaktEvent
    @Environment(\.dismiss) private var dismiss
    @State private var design = FlyerDesign.plakat
    @State private var color = Self.colors[0]
    @State private var title = ""
    @State private var note = ""
    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    @State private var message: String?

    static let colors: [Color] = [
        Color(red: 0.83, green: 0.18, blue: 0.14), Color(red: 0.95, green: 0.49, blue: 0.05), Color(red: 0.10, green: 0.36, blue: 0.75),
        Color(red: 0.09, green: 0.47, blue: 0.30), Color(red: 0.42, green: 0.17, blue: 0.62), Color(red: 0.12, green: 0.12, blue: 0.14),
    ]

    private var page: FlyerPage {
        let place = [event.adresse, [event.plz, event.ort].filter { !$0.isEmpty }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n")
        return FlyerPage(design: design, color: color, content: FlyerContent(title: title, date: event.detailDateText, place: place, note: note), photo: photo)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: RVSpacing.l) {
                    page.scaleEffect(0.7).frame(width: FlyerPage.size.width * 0.7, height: FlyerPage.size.height * 0.7)
                        .clipShape(RoundedRectangle(cornerRadius: RVRadius.s))
                        .accessibilityLabel(featureText("Vorschau des Flyers", "Flyer preview"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: RVSpacing.s) {
                            ForEach(FlyerDesign.allCases) { value in
                                Button(value.title) { design = value }
                                    .font(.subheadline.weight(.semibold)).padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.s)
                                    .foregroundColor(design == value ? AppColor.onBrand : AppColor.textPrimary)
                                    .background(design == value ? AppColor.pulse : AppColor.surfaceRaised, in: Capsule())
                            }
                        }
                    }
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
                    Button(featureText("In die Galerie speichern", "Save to gallery")) {
                        Task { busy = true; message = await PhotoSaver.save(PhotoSaver.render(page)); busy = false }
                    }.buttonStyle(SafetyPrimaryStyle()).disabled(busy)
                }.padding(RVSpacing.l)
            }
            .background(AppColor.background.ignoresSafeArea()).foregroundColor(AppColor.textPrimary)
            .navigationTitle(featureText("Flyer erstellen", "Create flyer")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(featureText("Fertig", "Done")) { dismiss() } } }
            .task {
                if title.isEmpty { title = event.name }
                if photo == nil, let first = event.photoList.first { await load(first.url) }
            }
            .toast($message)
            .onChange(of: picked) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image }
                    else { message = featureText("Das Bild konnte nicht geladen werden.", "The image could not be loaded.") }
                    picked = nil
                }
            }
        }
    }

    private var photoChoice: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RVSpacing.s) {
                Button { photo = nil } label: { tile { Image(systemName: "nosign") } }.accessibilityLabel(featureText("Ohne Foto", "No photo"))
                PhotosPicker(selection: $picked, matching: .images) { tile { Image(systemName: "photo.badge.plus") } }
                    .accessibilityLabel(featureText("Eigenes Bild wählen", "Choose your own image"))
                ForEach(event.photoList, id: \.url) { entry in
                    if let url = URL(string: entry.vorschauUrl) {
                        Button { Task { await load(entry.url) } } label: {
                            CachedAsyncImage(url: url) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() } else { AppColor.surfaceRaised }
                            }.frame(width: 62, height: 62).clipShape(RoundedRectangle(cornerRadius: RVRadius.s)).contentShape(Rectangle())
                        }.accessibilityLabel(featureText("Foto vom Termin", "Event photo"))
                    }
                }
            }
        }
    }

    private func tile<Icon: View>(@ViewBuilder _ icon: () -> Icon) -> some View {
        icon().font(.title3).frame(width: 62, height: 62).background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: RVRadius.s))
    }

    /// Das Foto muss vor dem Ausgeben geladen sein, ein nachladendes Bild käme nicht mit ins Bild.
    private func load(_ address: String) async {
        guard let url = URL(string: address), url.scheme == "https",
              let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return }
        photo = image
    }
}

/// Knopf am Termin: Jeder kann einen Flyer erstellen.
struct EventFlyerButton: ViewModifier {
    let event: ZweitaktEvent
    @State private var showFlyer = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showFlyer = true } label: { Image(systemName: "photo.on.rectangle.angled") }
                        .accessibilityLabel(featureText("Flyer erstellen", "Create flyer"))
                }
            }
            .sheet(isPresented: $showFlyer) { EventFlyerEditor(event: event) }
    }
}
