import SwiftUI
import PhotosUI

/// Neue Suche anlegen. Mit `prefill` aus der Garage werden Name, Art und Foto übernommen.
@MainActor
struct VehicleSearchFormView: View {
    let prefill: ScooterProfile?
    let onCreated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = VehicleSearchDraft()
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var locating = false
    @State private var sending = false
    @State private var toast: String?
    @StateObject private var location = CurrentLocationOnce()

    private let repository = VehicleSearchRepository()

    private var ready: Bool {
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
            && draft.place.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
            && photoData != nil && latitude != nil && !sending
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(featureText("Foto", "Photo")) {
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 190).frame(maxWidth: .infinity)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(featureText("Foto vom Fahrzeug wählen", "Choose a photo of the vehicle"), systemImage: "photo")
                    }
                }
                Section(featureText("Fahrzeug", "Vehicle")) {
                    HStack {
                        Text(featureText("Art", "Type"))
                        Spacer()
                        Menu {
                            vehicleCategoryMenuGroups { draft.category = $0 }
                        } label: {
                            HStack(spacing: 4) {
                                Text(draft.category.localizedLabel)
                                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                            }
                        }
                    }
                    TextField(featureText("z. B. Simson S51, grün", "e.g. Simson S51, green"), text: $draft.title)
                    Picker(featureText("Was ist passiert?", "What happened?"), selection: $draft.stolen) {
                        Text(featureText("Gestohlen", "Stolen")).tag(true)
                        Text(featureText("Verloren", "Lost")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    TextField(featureText("Woran erkennt man es?", "How can it be recognised?"), text: $draft.details, axis: .vertical)
                        .lineLimit(2...5)
                    TextField(featureText("Rahmennummer (nur die letzten 4 werden gespeichert)", "Frame number (only the last 4 are stored)"), text: $draft.frameNumber)
                        .autocorrectionDisabled()
                }
                Section(featureText("Zuletzt gesehen", "Last seen")) {
                    DatePicker(featureText("Wann", "When"), selection: $draft.lastSeenAt, in: ...Date())
                    TextField(featureText("Wo? z. B. Stadt, Bahnhof", "Where? e.g. town, station"), text: $draft.place)
                    Button { Task { await locate() } } label: {
                        Label(latitude == nil
                              ? featureText("Meinen Standort für die Umkreissuche nutzen", "Use my location for the nearby search")
                              : featureText("Standort übernommen (auf ca. 1 km gerundet)", "Location added (rounded to about 1 km)"),
                              systemImage: latitude == nil ? "location" : "checkmark.circle.fill")
                    }
                    .disabled(locating)
                }
                Section {
                    TextField(featureText("Aktenzeichen der Polizei (freiwillig)", "Police reference (optional)"), text: $draft.policeReference)
                } footer: {
                    Text(featureText("Gesucht wird nur dein eigenes Fahrzeug. Keine Namen oder Fotos von Verdächtigen. Die Suche läuft 30 Tage.",
                                     "Search only for your own vehicle. No names or photos of suspects. The search runs for 30 days."))
                }
            }
            .navigationTitle(featureText("Suche starten", "Start search"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(featureText("Abbrechen", "Cancel")) { dismiss() }.disabled(sending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending { ProgressView() }
                    else { Button(featureText("Veröffentlichen", "Publish")) { Task { await publish() } }.disabled(!ready) }
                }
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) { setPhoto(data) }
                    else { toast = featureText("Das Foto konnte nicht gelesen werden.", "Could not read the photo.") }
                }
            }
            .task { await applyPrefill() }
            .interactiveDismissDisabled(sending)
            .toast($toast, isError: true)
        }
    }

    private func setPhoto(_ data: Data) {
        do { photoData = try RVImagePrep.jpeg(from: data, maxPixel: 1600, maxBytes: 2 * 1024 * 1024) }
        catch { toast = error.localizedDescription }
    }

    private func applyPrefill() async {
        guard let vehicle = prefill, draft.title.isEmpty else { return }
        draft.category = vehicle.vehicleCategory
        draft.title = String("\(vehicle.brand) \(vehicle.model)".trimmingCharacters(in: .whitespaces).prefix(60))
        if let text = vehicle.photoUrl, let url = URL(string: text),
           let (data, _) = try? await URLSession.shared.data(from: url), photoData == nil {
            setPhoto(data)
        }
    }

    private func locate() async {
        locating = true
        defer { locating = false }
        if let position = await location.fetch() {
            latitude = position.coordinate.latitude
            longitude = position.coordinate.longitude
        } else {
            toast = featureText("Der Standort ist nicht verfügbar. Bitte die Freigabe prüfen.", "Location unavailable. Please check the permission.")
        }
    }

    private func publish() async {
        guard let photoData, let latitude, let longitude else { return }
        sending = true
        defer { sending = false }
        do {
            _ = try await repository.create(draft, jpeg: photoData, latitude: latitude, longitude: longitude)
            onCreated()
            dismiss()
        } catch {
            toast = error.localizedDescription
        }
    }
}
