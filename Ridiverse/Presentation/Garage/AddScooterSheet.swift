import SwiftUI
import PhotosUI

/// Fahrzeug hinzufügen: Foto (optional, wird Garagen-Hintergrund), Typ, Marke, Modell, Name. Android: `AddVehicleSheet`.
struct AddScooterSheet: View {
    @Environment(\.dismiss) private var dismiss

    let models: [ScooterModel]
    let onSave: (ScooterProfile, Data?, CareSetup) -> Void

    @State private var category: VehicleCategory
    @State private var brand = ""
    @State private var model = ""
    @State private var nickname = ""
    @State private var photoItem: PhotosPickerItem?
    /// iCloud-Fotos brauchen einen Moment; so lange nicht ohne Bild speichern.
    @State private var loadingPhoto = false
    @State private var photoData: Data?
    @State private var photoError = false
    @State private var care = CareSetup()

    init(models: [ScooterModel], defaultCategory: VehicleCategory, onSave: @escaping (ScooterProfile, Data?, CareSetup) -> Void) {
        self.models = models
        self.onSave = onSave
        _category = State(initialValue: defaultCategory)
    }

    /// Bekannte Stunt-Scooter-Marken; die Modell-Liste vom Server kennt diese Fahrzeugart noch nicht.
    private static let stuntBrands = ["Blunt", "Chilli", "District", "Ethic DTC", "Lucky", "Madd Gear", "Native", "Triad"]

    private var brandSuggestions: [String] {
        let pool = models.filter { $0.vehicleCategory == category }
        let needle = brand.trimmingCharacters(in: .whitespaces).lowercased()
        let all = Array(Set(pool.map { $0.brand } + (category == .stuntScooter ? Self.stuntBrands : []))).sorted()
        if needle.isEmpty { return Array(all.prefix(8)) }
        let matches = all.filter { $0.lowercased().contains(needle) && $0.lowercased() != needle }
        return Array(matches.prefix(8))
    }

    private var modelSuggestions: [String] {
        let pool = models.filter { $0.vehicleCategory == category && $0.brand.lowercased() == brand.trimmingCharacters(in: .whitespaces).lowercased() }
        let needle = model.trimmingCharacters(in: .whitespaces).lowercased()
        let all = Array(Set(pool.map { $0.model })).sorted()
        if needle.isEmpty { return Array(all.prefix(8)) }
        return Array(all.filter { $0.lowercased().contains(needle) && $0.lowercased() != needle }.prefix(8))
    }

    private var canSave: Bool {
        !brand.trimmingCharacters(in: .whitespaces).isEmpty && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    photoPicker
                    if photoError {
                        Text(featureText("Das Foto konnte nicht gelesen werden. Bitte ein anderes Bild wählen.", "Could not read the photo. Please choose another image."))
                            .font(.footnote).foregroundColor(AppColor.error)
                    }

                    sectionLabel(featureText("Fahrzeugtyp", "Vehicle type"))
                    VehicleCategorySingleSelectRow(selected: $category)

                    sectionLabel(featureText("Marke und Modell", "Brand and model"))
                    RidiverseTextField(label: LocalizedStringKey(featureText("Marke", "Brand")), text: $brand, capitalization: .words)
                    suggestionRow(brandSuggestions) { brand = $0 }
                    RidiverseTextField(label: LocalizedStringKey(featureText("Modell", "Model")), text: $model, capitalization: .words)
                    suggestionRow(modelSuggestions) { model = $0 }

                    sectionLabel(featureText("Name (optional)", "Name (optional)"))
                    RidiverseTextField(label: LocalizedStringKey(featureText("z. B. Blitz", "e.g. Lightning")), text: $nickname, capitalization: .words)
                    Text(featureText("Den Namen kannst du später mit dem Stift ändern.", "You can change the name later with the pencil."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)

                    sectionLabel(featureText("Pflege", "Care"))
                    CarePlanPicker(plan: $care.plan)
                    careToggle(featureText("Heute alles geprüft", "Everything checked today"), isOn: $care.startFresh)
                    careToggle(featureText("Ans Fällige erinnern", "Remind me when due"), isOn: $care.reminders)
                }
                .padding(RVSpacing.xl)
            }
            .background(Color.clear)
            .safeAreaInset(edge: .bottom) {
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Hinzufügen", "Add")), isLoading: loadingPhoto, isEnabled: canSave && !loadingPhoto) {
                    onSave(ScooterProfile(
                        vehicleCategory: category,
                        brand: brand.trimmingCharacters(in: .whitespaces),
                        model: model.trimmingCharacters(in: .whitespaces),
                        nickname: String(nickname.trimmingCharacters(in: .whitespaces).prefix(40))
                    ), photoData, care)
                    dismiss()
                }
                .padding(.horizontal, RVSpacing.xl).padding(.vertical, RVSpacing.m)
                .background(.ultraThinMaterial)
            }
            .navigationTitle(featureText("Fahrzeug hinzufügen", "Add vehicle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(featureText("Abbrechen", "Cancel")) { dismiss() } }
            }
        }
        .rideverseAppearance()
        .rvGlassSheet()
        .onChange(of: photoItem) { value in
            guard let value else { return }
            Task {
                loadingPhoto = true
                defer { loadingPhoto = false }
                let data = try? await value.loadTransferable(type: Data.self)
                photoError = data == nil
                if let data { photoData = data }
            }
        }
    }

    /// Auswahlfläche fürs Foto mit klarem Hinweis, wofür es verwendet wird.
    private var photoPicker: some View {
        PhotosPicker(selection: $photoItem, matching: .images) {
            ZStack {
                if let photoData, let image = UIImage(data: photoData) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 180).clipped()
                    VStack {
                        Spacer()
                        Label(featureText("Foto ändern", "Change photo"), systemImage: "arrow.triangle.2.circlepath.camera")
                            .font(.caption.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, RVSpacing.m).padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .environment(\.colorScheme, .dark)
                            .padding(RVSpacing.s)
                    }
                } else {
                    VStack(spacing: RVSpacing.s) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 24, weight: .semibold)).foregroundColor(AppColor.onBrand)
                            .frame(width: 56, height: 56).background(AppColor.brandGradient, in: Circle())
                        Text(featureText("Foto hinzufügen", "Add photo")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                        Text(featureText("Optional – das Foto steht groß in deiner Garage.", "Optional – the photo is shown large in your garage."))
                            .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, RVSpacing.l)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 180)
            .background(AppColor.fieldGlass)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, style: StrokeStyle(lineWidth: 1, dash: photoData == nil ? [6, 4] : [])))
            // Das gewählte Foto darf keine Tipps auf die Felder darüber und darunter abfangen.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func careToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).font(.subheadline).foregroundColor(AppColor.textPrimary) }.tint(AppColor.pulse)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
    }

    @ViewBuilder
    private func suggestionRow(_ suggestions: [String], pick: @escaping (String) -> Void) -> some View {
        if !suggestions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        RidiverseChip(title: suggestion, onDark: false) { pick(suggestion) }
                    }
                }
            }
        }
    }
}
