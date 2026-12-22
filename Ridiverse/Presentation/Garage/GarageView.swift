import SwiftUI
import PhotosUI
import ImageIO

@MainActor
final class GarageViewModel: ObservableObject {
    @Published var scooters: [ScooterProfile] = []
    @Published var models: [ScooterModel] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var toast: String?

    private let garage = GarageRepository()
    private let modelRepo = ScooterModelRepository()

    func load(uid: String) async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            scooters = try await garage.getScooters(ownerUid: uid)
        } catch {
            loadError = error.localizedDescription
        }
        models = (try? await modelRepo.getModels()) ?? []
    }

    /// Legt das Fahrzeug an und lädt – falls gewählt – direkt das Foto hoch (wird zum Garagen-Hintergrund).
    func add(_ scooter: ScooterProfile, photo: Data?, uid: String) async {
        do {
            let id = try await garage.addScooter(scooter)
            if let photo { try await uploadPhoto(id: id, data: photo) }
            scooters = try await garage.getScooters(ownerUid: uid)
        } catch {
            toast = featureText("Speichern fehlgeschlagen: ", "Saving failed: ") + error.localizedDescription
            scooters = (try? await garage.getScooters(ownerUid: uid)) ?? scooters
        }
    }

    func rename(_ scooter: ScooterProfile, to nickname: String, uid: String) async {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await garage.renameScooter(ownerUid: uid, scooterId: scooter.id, nickname: name)
            if let index = scooters.firstIndex(where: { $0.id == scooter.id }) { scooters[index].nickname = String(name.prefix(40)) }
        } catch { toast = featureText("Umbenennen fehlgeschlagen: ", "Renaming failed: ") + error.localizedDescription }
    }

    func updatePhoto(id: String, data: Data, uid: String) async {
        do {
            try await uploadPhoto(id: id, data: data)
            scooters = try await garage.getScooters(ownerUid: uid)
        } catch { toast = error.localizedDescription }
    }

    /// Verkleinert auf 1600 px (JPEG ohne Metadaten, ≤ 5 MB) wie Android `JpegImagePreparer` und lädt hoch.
    /// V3: gemeinsame Aufbereitung `RVImagePrep` (auch große 48-MP-Fotos, Rückfall über UIImage, verständliche Fehlertexte statt -1016).
    private func uploadPhoto(id: String, data: Data) async throws {
        let jpeg = try RVImagePrep.jpeg(from: data)
        try await garage.updatePhoto(vehicleId: id, jpeg: jpeg)
    }

    func delete(_ scooter: ScooterProfile, uid: String) async {
        scooters.removeAll { $0.id == scooter.id }
        do {
            try await garage.deleteScooter(ownerUid: uid, scooterId: scooter.id)
            // Der Server-Stand enthält das ggf. neu gewählte aktive Fahrzeug.
            scooters = (try? await garage.getScooters(ownerUid: uid)) ?? scooters
        } catch {
            toast = "Löschen fehlgeschlagen: \(error.localizedDescription)"
            scooters = (try? await garage.getScooters(ownerUid: uid)) ?? scooters
        }
    }

    func select(_ scooter: ScooterProfile, uid: String) async {
        for index in scooters.indices { scooters[index].isSelected = scooters[index].id == scooter.id }
        do {
            try await garage.selectScooter(ownerUid: uid, scooterId: scooter.id)
        } catch {
            toast = "Auswahl fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}

private func iconName(for category: VehicleCategory) -> String {
    switch category {
    case .eScooter: return "scooter"
    case .moped: return "bicycle"
    case .eBike: return "bolt.fill"
    case .eMotorcycle: return "bolt.fill"
    case .simson: return "gearshape.fill"
    case .other: return "ellipsis.circle.fill"
    case .car: return "car"
    case .zuendapp, .hercules, .kreidler, .honda: return "gearshape.fill"
    }
}

struct GarageView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = GarageViewModel()
    @State private var showAdd = false
    @State private var showActions = false
    @State private var showBackgrounds = false
    @State private var uploadBackground = false
    @StateObject private var backgrounds = CommunityGarageBackgrounds()
    @State private var photoItem: PhotosPickerItem?
    @State private var photoVehicleId: String?
    @State private var showPhotoPicker = false
    @State private var pendingDelete: ScooterProfile?
    @State private var renaming: ScooterProfile?
    @State private var renameText = ""
    @State private var missingVehicle: ScooterProfile?
    @State private var searchNotice: String?

    var body: some View {
        ZStack {
            GarageBackdrop(photoUrl: backgrounds.selectedURL ?? activeScooter?.photoUrl)

            VStack(alignment: .leading, spacing: RVSpacing.m) {
                // V15: „Hinzufügen“ steht oben in der Leiste statt als schwebender Knopf über der Liste.
                HStack(alignment: .center) {
                    Button { showActions = true } label: {
                        Label(featureText("Hinzufügen", "Add"), systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(AppColor.onBrand)
                            .padding(.horizontal, RVSpacing.m).padding(.vertical, 8)
                            .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
                    }
                    .buttonStyle(RVPressStyle())
                    .accessibilityLabel(featureText("Fahrzeug oder Hintergrund hinzufügen", "Add vehicle or background"))
                    Spacer()
                    NavigationLink { FuelStationsView() } label: {
                        Label(featureText("Tankstellen", "Fuel stations"), systemImage: "fuelpump.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(AppColor.textPrimary)
                            .padding(.horizontal, RVSpacing.m).padding(.vertical, 8)
                            .rvGlass(cornerRadius: RVRadius.l)
                    }
                }
                .padding(.horizontal, RVSpacing.xl)
                .padding(.top, RVSpacing.m)

                if let active = activeScooter { activeHeader(active) }
                if vm.isLoading && vm.scooters.isEmpty {
                    ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = vm.loadError, vm.scooters.isEmpty {
                    ErrorStateView(message: error) {
                        if let uid = auth.currentUser?.uid { Task { await vm.load(uid: uid) } }
                    }
                } else if vm.scooters.isEmpty {
                    emptyGarage
                } else {
                    vehicleList
                }
            }
        }
        .task {
            if let uid = auth.currentUser?.uid { await vm.load(uid: uid); await backgrounds.refresh() }
        }
        .confirmationDialog("Garage",isPresented:$showActions,titleVisibility:.visible){
            Button(featureText("Fahrzeug hinzufügen","Add vehicle")){showAdd=true}
            Button(featureText("Hintergrund hochladen","Upload background")){uploadBackground=true;showBackgrounds=true}
            Button(featureText("Hintergrund herunterladen","Download background")){uploadBackground=false;showBackgrounds=true}
        }
        .sheet(isPresented:$showBackgrounds){CommunityGarageBackgroundsView(model:backgrounds,uploadMode:uploadBackground)}
        .sheet(isPresented: $showAdd) {
            if let user = auth.currentUser {
                AddScooterSheet(models: vm.models, defaultCategory: user.vehicleCategories.first ?? .eScooter) { scooter, photo in
                    var toSave = scooter
                    toSave.ownerUid = user.uid
                    Task { await vm.add(toSave, photo: photo, uid: user.uid) }
                }
            }
        }
        // Löschen nur nach Bestätigung (Wischen nach links öffnet nur die Rückfrage).
        .confirmationDialog(featureText("Fahrzeug löschen?", "Delete vehicle?"), isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button(featureText("Löschen", "Delete"), role: .destructive) {
                if let scooter = pendingDelete, let uid = auth.currentUser?.uid {
                    Task { await vm.delete(scooter, uid: uid) }
                }
                pendingDelete = nil
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: {
            Text(featureText("Das Fahrzeug und sein Foto werden aus deiner Garage entfernt.", "The vehicle and its photo are removed from your garage."))
        }
        .alert(featureText("Name ändern", "Rename"), isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField(featureText("Name", "Name"), text: $renameText)
            Button(featureText("Speichern", "Save")) {
                if let scooter = renaming, let uid = auth.currentUser?.uid {
                    let name = renameText
                    Task { await vm.rename(scooter, to: name, uid: uid) }
                }
                renaming = nil
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { renaming = nil }
        } message: {
            Text(featureText("Leer lassen, um Marke und Modell anzuzeigen.", "Leave empty to show brand and model."))
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { value in
            guard let value, let id = photoVehicleId, let uid = auth.currentUser?.uid else { return }
            Task {
                // V3: Konnte das Foto nicht gelesen werden (z. B. noch in iCloud), gab es vorher keine Rückmeldung – es passierte einfach nichts.
                if let data = try? await value.loadTransferable(type: Data.self) { await vm.updatePhoto(id: id, data: data, uid: uid) }
                else { vm.toast = featureText("Das Foto konnte nicht gelesen werden. Bitte ein anderes Bild wählen.", "Could not read the photo. Please choose another image.") }
                photoItem = nil
            }
        }
        .sheet(item: $missingVehicle) { vehicle in
            VehicleSearchFormView(prefill: vehicle) {
                searchNotice = featureText("Suche veröffentlicht – du findest sie unter „Vermisst“.", "Search published – see “Missing”.")
            }
        }
        .toast($searchNotice)
        .toast($vm.toast, isError: true)
    }

    /// Das aktive Fahrzeug bestimmt den Hintergrund (vorhandenes `photoUrl`, keine neue Datenhaltung).
    private var activeScooter: ScooterProfile? { vm.scooters.first(where: { $0.isSelected }) ?? vm.scooters.first }

    private func displayName(_ scooter: ScooterProfile) -> String {
        scooter.nickname.isEmpty ? "\(scooter.brand) \(scooter.model)" : scooter.nickname
    }

    private func activeHeader(_ scooter: ScooterProfile) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            Text(featureText("Aktives Fahrzeug", "Active vehicle"))
                .font(RVType.section).foregroundColor(AppColor.accent)
            Text(displayName(scooter))
                .font(RVType.display).foregroundColor(AppColor.textPrimary).lineLimit(2).minimumScaleFactor(0.7)
            Text("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)")
                .font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(1)
            if scooter.photoUrl == nil {
                Button { photoVehicleId = scooter.id; showPhotoPicker = true } label: {
                    Label(featureText("Foto hinzufügen – wird dein Garagen-Hintergrund", "Add a photo – it becomes your garage background"), systemImage: "photo.badge.plus")
                        .font(.footnote.weight(.semibold)).foregroundColor(AppColor.accent)
                        .padding(.horizontal, RVSpacing.m).padding(.vertical, 8)
                        .rvGlass(cornerRadius: RVRadius.l)
                }
                .padding(.top, RVSpacing.s)
            }
        }
        .padding(.horizontal, RVSpacing.xl)
        .padding(.top, scooter.photoUrl == nil ? RVSpacing.m : 110)
        .padding(.bottom, RVSpacing.s)
        .animation(.easeInOut(duration: 0.35), value: scooter.id)
    }

    private var emptyGarage: some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 30, weight: .semibold)).foregroundColor(AppColor.onBrand)
                .frame(width: 68, height: 68).background(AppColor.brandGradient, in: Circle())
            Text(featureText("Deine Garage ist noch leer", "Your garage is still empty")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Füge dein erstes Fahrzeug hinzu – mit Foto wird es zum Hintergrund deiner Garage.", "Add your first vehicle – with a photo it becomes your garage background."))
                .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            Button { showAdd = true } label: {
                Text(featureText("Fahrzeug hinzufügen", "Add vehicle")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, RVSpacing.xl).frame(height: 44).background(AppColor.brandGradient, in: Capsule())
            }
        }
        .padding(RVSpacing.xl)
        .frame(maxWidth: .infinity)
        .rvGlass(cornerRadius: RVRadius.xl)
        .padding(.horizontal, RVSpacing.xl)
        .frame(maxHeight: .infinity)
    }

    /// Liste statt ScrollView, damit Wischen zum Löschen (System-Geste) funktioniert. Hintergrund bleibt durchsichtig.
    private var vehicleList: some View {
        List {
            NavigationLink { RideLogView() } label: { GarageRideStrip() }
                .listRowBackground(rowBackground())
                .listRowSeparatorTint(AppColor.separator)
                .listRowInsets(EdgeInsets(top: RVSpacing.m, leading: RVSpacing.xl, bottom: RVSpacing.m, trailing: RVSpacing.xl))
            ForEach(vm.scooters) { scooter in
                card(scooter)
                    .listRowBackground(rowBackground(active: scooter.isSelected))
                    .listRowSeparatorTint(AppColor.separator)
                    .listRowInsets(EdgeInsets(top: RVSpacing.m, leading: RVSpacing.xl, bottom: RVSpacing.m, trailing: RVSpacing.xl))
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDelete = scooter } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
                        if FeatureSwitch.vehicleSearchEnabled(for: auth.currentUser?.role) {
                            Button { missingVehicle = scooter } label: { Label(featureText("Als gestohlen melden", "Report stolen"), systemImage: "magnifyingglass") }
                                .tint(AppColor.orange)
                        }
                    }
            }
            Text(FeatureSwitch.vehicleSearchEnabled(for: auth.currentUser?.role) ? featureText("Nach links wischen: löschen oder als gestohlen melden", "Swipe left: delete or report stolen") : featureText("Nach links wischen: löschen", "Swipe left: delete"))
                .font(.caption2).foregroundColor(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if FeatureSwitch.scooterConnect {
                NavigationLink { ScooterConnectView() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "dot.radiowaves.left.and.right").foregroundColor(AppColor.textPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(featureText("Roller verbinden", "Connect scooter")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                            Text(featureText("Xiaomi/Ninebot über Bluetooth", "Xiaomi/Ninebot via Bluetooth")).font(.caption).foregroundColor(AppColor.textSecondary)
                        }
                        Spacer()
                    }
                }
                .listRowBackground(rowBackground())
                .listRowSeparatorTint(AppColor.separator)
                .listRowInsets(EdgeInsets(top: RVSpacing.m, leading: RVSpacing.xl, bottom: RVSpacing.m, trailing: RVSpacing.xl))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
    }

    /// Zeilenfläche: leicht durchscheinend über dem Garagenfoto; das aktive Fahrzeug trägt links einen Akzentstreifen.
    private func rowBackground(active: Bool = false) -> some View {
        ZStack(alignment: .leading) {
            AppColor.glassTint
            if active { Rectangle().fill(AppColor.pulse).frame(width: 3) }
        }
    }

    private func card(_ scooter: ScooterProfile) -> some View {
        HStack(spacing: RVSpacing.m) {
            Button { photoVehicleId = scooter.id; showPhotoPicker = true } label: {
                ZStack(alignment: .bottomTrailing) {
                    if let photo = scooter.photoUrl, let url = URL(string: photo) {
                        CachedAsyncImage(url: url) { phase in if let image = phase.image { image.resizable().scaledToFill() } else { ProgressView() } }
                            .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    } else {
                        Image(systemName: iconName(for: scooter.vehicleCategory)).font(.system(size: 22, weight: .semibold))
                            .foregroundColor(AppColor.onBrand)
                            .frame(width: 52, height: 52)
                            .background(AppColor.brandGradient, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    }
                    Image(systemName: "camera.fill").font(.system(size: 9, weight: .bold)).foregroundColor(AppColor.textPrimary)
                        .frame(width: 18, height: 18).background(.ultraThinMaterial, in: Circle()).offset(x: 4, y: 4)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(featureText("Foto ändern", "Change photo"))
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName(scooter)).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)")
                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: RVSpacing.s)
            Button { renameText = scooter.nickname; renaming = scooter } label: {
                Image(systemName: "pencil").font(.system(size: 15, weight: .semibold)).foregroundColor(AppColor.textPrimary)
                    .frame(width: 34, height: 34).background(AppColor.fieldGlass, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(featureText("Name ändern", "Rename"))
            Button {
                if let uid = auth.currentUser?.uid { Task { await vm.select(scooter, uid: uid) } }
            } label: {
                Image(systemName: scooter.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundColor(scooter.isSelected ? AppColor.accent : AppColor.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(scooter.isSelected ? featureText("Aktives Fahrzeug", "Active vehicle") : featureText("Als aktiv wählen", "Set as active"))
        }
        .accessibilityElement(children: .contain)
    }
}

/// Hintergrund der Garage: Foto des aktiven Fahrzeugs über den ganzen Bildschirm. Nach unten geht es weich in eine
/// weichgezeichnete Fassung desselben Fotos über, darüber ein leichter Verlauf für die Lesbarkeit in Hell und Dunkel.
/// Ohne Foto die normale Fläche. Android: `GarageBackdrop` in `GarageScreen.kt`.
private struct GarageBackdrop: View {
    let photoUrl: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AppColor.background
                if let photoUrl, let url = URL(string: photoUrl) {
                    CachedAsyncImage(url: url) { phase in
                        if let image = phase.image {
                            ZStack {
                                image.resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                                // Weicher, verschwommener Übergang: unscharfe Kopie, nach unten zunehmend sichtbar.
                                image.resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                                    .blur(radius: 30, opaque: true)
                                    .mask(LinearGradient(stops: [
                                        .init(color: .clear, location: 0.30),
                                        .init(color: .black.opacity(0.6), location: 0.50),
                                        .init(color: .black, location: 0.68),
                                    ], startPoint: .top, endPoint: .bottom))
                            }
                            .transition(.opacity)
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .id(photoUrl)
                    LinearGradient(
                        stops: [
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.55 : 0.5), location: 0),
                            .init(color: AppColor.background.opacity(0.12), location: 0.22),
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.35 : 0.3), location: 0.45),
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.62 : 0.58), location: 0.7),
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.78 : 0.74), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }
}

/// Fahrzeug hinzufügen: Foto (optional, wird Garagen-Hintergrund), Typ, Marke, Modell, Name. Android: `AddVehicleSheet`.
struct AddScooterSheet: View {
    @Environment(\.dismiss) private var dismiss

    let models: [ScooterModel]
    let onSave: (ScooterProfile, Data?) -> Void

    @State private var category: VehicleCategory
    @State private var brand = ""
    @State private var model = ""
    @State private var nickname = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?

    init(models: [ScooterModel], defaultCategory: VehicleCategory, onSave: @escaping (ScooterProfile, Data?) -> Void) {
        self.models = models
        self.onSave = onSave
        _category = State(initialValue: defaultCategory)
    }

    private var brandSuggestions: [String] {
        let pool = models.filter { $0.vehicleCategory == category }
        let needle = brand.trimmingCharacters(in: .whitespaces).lowercased()
        let all = Array(Set(pool.map { $0.brand })).sorted()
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
                }
                .padding(RVSpacing.xl)
            }
            .background(Color.clear)
            .safeAreaInset(edge: .bottom) {
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Hinzufügen", "Add")), isEnabled: canSave) {
                    onSave(ScooterProfile(
                        vehicleCategory: category,
                        brand: brand.trimmingCharacters(in: .whitespaces),
                        model: model.trimmingCharacters(in: .whitespaces),
                        nickname: String(nickname.trimmingCharacters(in: .whitespaces).prefix(40))
                    ), photoData)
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
            Task { photoData = try? await value.loadTransferable(type: Data.self) }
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
                        Text(featureText("Optional – das Foto wird dein Garagen-Hintergrund.", "Optional – the photo becomes your garage background."))
                            .font(.caption).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, RVSpacing.l)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 180)
            .background(AppColor.fieldGlass)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous).stroke(AppColor.separator, style: StrokeStyle(lineWidth: 1, dash: photoData == nil ? [6, 4] : [])))
        }
        .buttonStyle(.plain)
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
