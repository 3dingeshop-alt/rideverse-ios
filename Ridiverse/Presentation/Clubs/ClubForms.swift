import SwiftUI
import PhotosUI

/// Gemeinsames Fotofeld der Club-Formulare.
struct ClubPhotoField: View {
    @Binding var image: UIImage?
    @State private var pick: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $pick, matching: .images) {
            ZStack {
                AppColor.accentSoft
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Label(featureText("Foto wählen", "Choose photo"), systemImage: "photo.badge.plus").foregroundColor(AppColor.accent) }
            }
            .frame(height: 120).frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            // Ein gewähltes Foto darf nicht über das Feld hinaus Tipps abfangen (sonst ist das Textfeld darüber blockiert).
            .contentShape(Rectangle())
        }
        .onChange(of: pick) { item in
            Task { if let data = try? await item?.loadTransferable(type: Data.self) { image = UIImage(data: data) } }
        }
    }
}

/// Kurzer Status, solange das Bild hochgeladen und vom Server durch die KI geprüft wird.
struct ClubImageCheckStatus: View {
    var body: some View {
        HStack(spacing: RVSpacing.s) {
            ProgressView().tint(AppColor.accent)
            Text(featureText("Die KI prüft dein Bild …", "AI is checking your image …"))
                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ClubPostComposer: View {
    let clubId: String
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var image: UIImage?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            TextField(featureText("Was gibt's Neues?", "What's new?"), text: $text, axis: .vertical).lineLimit(3...10)
            ClubPhotoField(image: $image).listRowInsets(EdgeInsets())
            if busy && image != nil { ClubImageCheckStatus() }
            if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
        }
        .navigationTitle(featureText("Neuer Beitrag", "New post"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(featureText("Posten", "Post")) { Task { await send() } }
                    .disabled(busy || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && image == nil))
            }
        }
    }

    private func send() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let repo = ClubRepository()
            var url: String?
            if let image { url = try await repo.upload(image) }
            try await repo.createPost(clubId, text: text, imageUrl: url)
            dismiss()
        } catch { self.error = error.clubMessage }
    }
}

struct ClubVehicleForm: View {
    let clubId: String
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var year = ""
    @State private var image: UIImage?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            TextField(featureText("Fahrzeug, z. B. Simson S51", "Vehicle, e.g. Simson S51"), text: $name)
            TextField(featureText("Baujahr (freiwillig)", "Year (optional)"), text: $year).keyboardType(.numberPad)
            ClubPhotoField(image: $image).listRowInsets(EdgeInsets())
            Text(featureText("Alle, die den Club öffnen, sehen diesen Eintrag. Achte darauf, dass kein Kennzeichen oder Wohnhaus erkennbar ist.",
                             "Everyone who opens the club can see this entry. Make sure no number plate or home is recognisable."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if busy && image != nil { ClubImageCheckStatus() }
            if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
        }
        .navigationTitle(featureText("Fahrzeug zeigen", "Show vehicle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(featureText("Speichern", "Save")) { Task { await save() } }
                    .disabled(busy || name.trimmingCharacters(in: .whitespaces).count < 2)
            }
        }
    }

    private func save() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let repo = ClubRepository()
            var url: String?
            if let image { url = try await repo.upload(image) }
            try await repo.addVehicle(clubId, name: name, year: Int(year), imageUrl: url)
            dismiss()
        } catch { self.error = error.clubMessage }
    }
}
