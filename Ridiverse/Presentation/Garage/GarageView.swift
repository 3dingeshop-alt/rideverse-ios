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

    func add(_ scooter: ScooterProfile, uid: String) async {
        do {
            try await garage.addScooter(scooter)
            scooters = try await garage.getScooters(ownerUid: uid)
        } catch {
            toast = "Speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func updatePhoto(id: String, data: Data, uid: String) async {
        do {
            guard data.count <= 30 * 1024 * 1024,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary),
                  let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85) else { throw URLError(.cannotDecodeContentData) }
            try await garage.updatePhoto(vehicleId: id, jpeg: jpeg)
            scooters = try await garage.getScooters(ownerUid: uid)
        } catch { toast = error.localizedDescription }
    }

    func delete(_ scooter: ScooterProfile, uid: String) async {
        scooters.removeAll { $0.id == scooter.id }
        do {
            try await garage.deleteScooter(ownerUid: uid, scooterId: scooter.id)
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
    }
}

struct GarageView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = GarageViewModel()
    @State private var showAdd = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoVehicleId: String?
    @State private var showPhotoPicker = false
    @State private var pendingDelete: ScooterProfile?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                GarageBackdrop(photoUrl: activeScooter?.photoUrl)

                VStack(alignment: .leading, spacing: RVSpacing.l) {
                    HStack(alignment: .center) {
                        Text("Garage")
                            .font(.largeTitle.bold())
                            .foregroundColor(AppColor.textPrimary)
                        Spacer()
                        NavigationLink { MobilityMapView() } label: {
                            Label(featureText("Tankstellen & Ladepunkte", "Fuel & charging map"), systemImage: "fuelpump.fill")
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
                        EmptyStateView(message: "Deine Garage ist noch leer. Füge dein erstes Fahrzeug hinzu.", systemImage: "wrench.and.screwdriver")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(vm.scooters) { scooter in
                                    card(scooter)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 100)
                        }
                    }
                }

                // Sauberer Hinzufügen-Button ohne Hintergrundfläche/Schatten.
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(AppColor.onBrand)
                        .frame(width: 58, height: 58)
                        .background(AppColor.brandGradient)
                        .clipShape(Circle())
                }
                .padding(.trailing, 20)
                .padding(.bottom, 20)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            if let uid = auth.currentUser?.uid { await vm.load(uid: uid) }
        }
        .sheet(isPresented: $showAdd) {
            if let user = auth.currentUser {
                AddScooterSheet(models: vm.models, defaultCategory: user.vehicleCategories.first ?? .eScooter) { scooter in
                    var toSave = scooter
                    toSave.ownerUid = user.uid
                    Task { await vm.add(toSave, uid: user.uid) }
                }
            }
        }
        .confirmationDialog("Fahrzeug löschen?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let scooter = pendingDelete, let uid = auth.currentUser?.uid {
                    Task { await vm.delete(scooter, uid: uid) }
                }
                pendingDelete = nil
            }
            Button("Abbrechen", role: .cancel) { pendingDelete = nil }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { value in
            guard let value, let id = photoVehicleId, let uid = auth.currentUser?.uid else { return }
            Task { if let data = try? await value.loadTransferable(type: Data.self) { await vm.updatePhoto(id: id, data: data, uid: uid) } }
        }
        .toast($vm.toast, isError: true)
    }

    /// Das aktive Fahrzeug bestimmt den Hintergrund (vorhandenes `photoUrl`, keine neue Datenhaltung).
    private var activeScooter: ScooterProfile? { vm.scooters.first(where: { $0.isSelected }) ?? vm.scooters.first }

    private func activeHeader(_ scooter: ScooterProfile) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.xs) {
            Text(featureText("Aktives Fahrzeug", "Active vehicle").uppercased())
                .font(.caption.weight(.semibold)).tracking(0.4).foregroundColor(AppColor.textSecondary)
            Text(scooter.nickname.isEmpty ? "\(scooter.brand) \(scooter.model)" : scooter.nickname)
                .font(.system(size: 30, weight: .bold)).foregroundColor(AppColor.textPrimary).lineLimit(2)
            Text("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)")
                .font(.subheadline).foregroundColor(AppColor.textSecondary).lineLimit(1)
        }
        .padding(.horizontal, RVSpacing.xl)
        .padding(.top, 120)
        .padding(.bottom, RVSpacing.s)
        .animation(.easeInOut(duration: 0.35), value: scooter.id)
    }

    private func card(_ scooter: ScooterProfile) -> some View {
        HStack(spacing: 14) {
            Button { photoVehicleId = scooter.id; showPhotoPicker = true } label: {
                if let photo = scooter.photoUrl, let url = URL(string: photo) {
                    AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { ProgressView() }
                        .frame(width: 48, height: 48).clipShape(Circle())
                } else { Image(systemName: iconName(for: scooter.vehicleCategory)).font(.system(size: 22, weight: .semibold)) }
            }.buttonStyle(.plain)
                .foregroundColor(AppColor.onBrand)
                .frame(width: 48, height: 48)
                .background(AppColor.brandGradient)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(scooter.nickname.isEmpty ? "\(scooter.brand) \(scooter.model)" : scooter.nickname)
                    .font(.headline)
                    .foregroundColor(AppColor.textPrimary)
                    .lineLimit(1)
                Text("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)")
                    .font(.caption)
                    .foregroundColor(AppColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                if let uid = auth.currentUser?.uid { Task { await vm.select(scooter, uid: uid) } }
            } label: {
                Image(systemName: scooter.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundColor(scooter.isSelected ? AppColor.accent : AppColor.textSecondary)
            }
            Button {
                pendingDelete = scooter
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 18))
                    .foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(RVSpacing.m + 2)
        .rvGlass(cornerRadius: RVRadius.l)
        .accessibilityElement(children: .contain)
    }
}

/// Hintergrund der Garage: Foto des aktiven Fahrzeugs, bildfüllend zugeschnitten, mit Verlauf zur
/// Hintergrundfarbe – Texte bleiben in Hell und Dunkel lesbar. Ohne Foto die normale Fläche.
private struct GarageBackdrop: View {
    let photoUrl: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AppColor.background
                if let photoUrl, let url = URL(string: photoUrl) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.35))) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height * 0.62)
                                .clipped()
                                .transition(.opacity)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height * 0.62)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .id(photoUrl)
                    LinearGradient(
                        stops: [
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.6 : 0.55), location: 0),
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.35 : 0.3), location: 0.22),
                            .init(color: AppColor.background.opacity(scheme == .dark ? 0.7 : 0.65), location: 0.42),
                            .init(color: AppColor.background, location: 0.62),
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

struct AddScooterSheet: View {
    @Environment(\.dismiss) private var dismiss

    let models: [ScooterModel]
    let onSave: (ScooterProfile) -> Void

    @State private var category: VehicleCategory
    @State private var brand = ""
    @State private var model = ""
    @State private var nickname = ""

    init(models: [ScooterModel], defaultCategory: VehicleCategory, onSave: @escaping (ScooterProfile) -> Void) {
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

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Fahrzeugtyp").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        VehicleCategorySingleSelectRow(selected: $category)

                        RidiverseTextField(label: "Marke", text: $brand, capitalization: .words)
                        suggestionRow(brandSuggestions) { brand = $0 }

                        RidiverseTextField(label: "Modell", text: $model, capitalization: .words)
                        suggestionRow(modelSuggestions) { model = $0 }

                        RidiverseTextField(label: "Spitzname (optional)", text: $nickname, capitalization: .words)

                        RidiversePrimaryButton(
                            title: "Hinzufügen",
                            isEnabled: !brand.trimmingCharacters(in: .whitespaces).isEmpty && !model.trimmingCharacters(in: .whitespaces).isEmpty
                        ) {
                            onSave(ScooterProfile(
                                vehicleCategory: category,
                                brand: brand.trimmingCharacters(in: .whitespaces),
                                model: model.trimmingCharacters(in: .whitespaces),
                                nickname: nickname.trimmingCharacters(in: .whitespaces)
                            ))
                            dismiss()
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Fahrzeug hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            }
        }
        .rideverseAppearance()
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
