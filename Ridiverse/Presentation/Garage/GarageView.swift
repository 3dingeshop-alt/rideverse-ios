import SwiftUI
import PhotosUI

/// Garage: aktives Fahrzeug groß im Bild, darunter Fahrten, Pflege und alle Fahrzeuge.
struct GarageView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = GarageViewModel()
    @StateObject private var backgrounds = CommunityGarageBackgrounds()
    @State private var rides = RideSummary()
    @State private var maintenance: [MaintenanceStatus] = []
    @State private var showAdd = false
    @State private var showActions = false
    @State private var showBackgrounds = false
    @State private var uploadBackground = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoVehicleId: String?
    @State private var showPhotoPicker = false
    @State private var pendingDelete: ScooterProfile?
    @State private var renaming: ScooterProfile?
    @State private var renameText = ""
    @State private var missingVehicle: ScooterProfile?
    @State private var searchNotice: String?
    @ObservedObject private var rider = RiderStore.shared
    /// Fahrzeug, dessen Sichtbarkeit im Profil gerade eingestellt wird.
    @State private var sharing: ScooterProfile?

    /// Erst wenn der Server die Freigaben kennt; vorher bleibt der Eintrag unsichtbar.
    private var canShare: Bool { rider.own(auth.currentUser?.uid) != nil }
    private var searchEnabled: Bool { FeatureSwitch.vehicleSearchEnabled(for: auth.currentUser?.role) }

    /// Inhalt ohne Dialoge (getrennt, damit der Compiler die lange Kette in `body` schnell auflöst).
    private var screen: some View {
        ZStack {
            GarageBackdrop(customUrl: backgrounds.selectedURL, vehicleLocal: vm.active.flatMap { vm.localPhotos[$0.id] }, vehicleUrl: vm.active?.photoUrl)
                .animation(.easeInOut(duration: RVMotion.medium), value: vm.active?.id)
            VStack(spacing: 0) {
                actionBar
                content
            }
        }
        .task {
            if let uid = auth.currentUser?.uid { await vm.load(uid: uid); await backgrounds.refresh(); await rider.loadOwn(uid: uid) }
        }
        .sheet(item: $sharing) { VehicleSharingSheet(vehicle: $0) }
        .onAppear { refreshLocal() }
        .onChange(of: vm.active) { _ in refreshLocal() }
    }

    var body: some View {
        screen
        .confirmationDialog("Garage",isPresented:$showActions,titleVisibility:.visible){
            Button(featureText("Fahrzeug hinzufügen","Add vehicle")){showAdd=true}
            Button(featureText("Hintergrund hochladen","Upload background")){uploadBackground=true;showBackgrounds=true}
            Button(featureText("Hintergrund auswählen","Choose background")){uploadBackground=false;showBackgrounds=true}
        }
        .sheet(isPresented:$showBackgrounds){CommunityGarageBackgroundsView(model:backgrounds,uploadMode:uploadBackground)}
        .sheet(isPresented: $showAdd) {
            if let user = auth.currentUser {
                AddScooterSheet(models: vm.models, defaultCategory: user.vehicleCategories.first ?? .eScooter) { scooter, photo, care in
                    Task { await vm.add(scooter, photo: photo, care: care, uid: user.uid) }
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
            guard let value, let id = photoVehicleId else { return }
            Task {
                // V3: Konnte das Foto nicht gelesen werden (z. B. noch in iCloud), gab es vorher keine Rückmeldung – es passierte einfach nichts.
                if let data = try? await value.loadTransferable(type: Data.self) { await vm.updatePhoto(id: id, data: data) }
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

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.scooters.isEmpty {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = vm.loadError, vm.scooters.isEmpty {
            ErrorStateView(message: error) {
                if let uid = auth.currentUser?.uid { Task { await vm.load(uid: uid) } }
            }
        } else if vm.scooters.isEmpty {
            emptyGarage
        } else {
            GeometryReader { geo in garageList(heroHeight: min(440, max(220, geo.size.height * 0.5))) }
        }
    }

    private var actionBar: some View {
        HStack {
            Button { showActions = true } label: {
                Label(featureText("Hinzufügen", "Add"), systemImage: "plus")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppColor.onBrand)
                    .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
            }
            .buttonStyle(RVPressStyle())
            .accessibilityLabel(featureText("Fahrzeug oder Hintergrund hinzufügen", "Add vehicle or background"))
            Spacer()
            NavigationLink { ToolsView() } label: {
                Label(featureText("Werkzeuge", "Tools"), systemImage: "wrench.adjustable")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppColor.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                    .rvGlass(cornerRadius: RVRadius.l)
            }
            NavigationLink { FuelStationsView() } label: {
                Label(featureText("Tanken & Laden", "Fuel & charging"), systemImage: "fuelpump.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppColor.textPrimary)
                    .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
                    .rvGlass(cornerRadius: RVRadius.l)
            }
        }
        .padding(.horizontal, RVSpacing.xl)
        .padding(.vertical, RVSpacing.m)
    }

    /// Werte vom Gerät neu lesen: beim Öffnen, nach dem Zurückkehren und bei einem Fahrzeugwechsel.
    private func refreshLocal() {
        rides = RideSummary.load()
        maintenance = vm.active.map { MaintenanceStore.statuses(for: $0) } ?? []
    }

    private func pickPhoto(_ scooter: ScooterProfile) { photoVehicleId = scooter.id; showPhotoPicker = true }

    private func startRename(_ scooter: ScooterProfile) { renameText = scooter.nickname; renaming = scooter }

    private var emptyGarage: some View {
        VStack(spacing: RVSpacing.m) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 30, weight: .semibold)).foregroundColor(AppColor.onBrand)
                .frame(width: 68, height: 68).background(AppColor.brandGradient, in: Circle())
            Text(featureText("Deine Garage ist noch leer", "Your garage is still empty")).font(.headline).foregroundColor(AppColor.textPrimary)
            Text(featureText("Füge dein erstes Fahrzeug hinzu – mit Foto steht es groß in deiner Garage.", "Add your first vehicle – with a photo it gets the big stage in your garage."))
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

    /// Liste statt ScrollView, damit Wischen (System-Geste) funktioniert. Alles rollt gemeinsam, auch das Fahrzeugfoto.
    private func garageList(heroHeight: CGFloat) -> some View {
        List {
            if let active = vm.active {
                Section {
                    GarageHero(scooter: active, localPhoto: vm.localPhotos[active.id], isUploading: vm.uploading.contains(active.id), height: heroHeight) { pickPhoto(active) }
                        .id(active.id)
                        .transition(.opacity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    NavigationLink { RideProgressView() } label: { GarageRideStrip(summary: rides) }
                        .listRowBackground(rowBackground())
                    NavigationLink { MaintenanceView(vehicle: active) } label: { maintenanceRow }
                        .listRowBackground(rowBackground())
                        .listRowSeparatorTint(AppColor.separator)
                }
            }
            Section {
                ForEach(vm.scooters) { scooter in
                    vehicleRow(scooter)
                        .listRowBackground(rowBackground(active: scooter.isSelected))
                        .listRowSeparatorTint(AppColor.separator)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // Ohne `role: .destructive`: Die Zeile soll erst nach der Rückfrage verschwinden.
                            Button { pendingDelete = scooter } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }.tint(AppColor.error)
                            if searchEnabled {
                                Button { missingVehicle = scooter } label: { Label(featureText("Als gestohlen melden", "Report stolen"), systemImage: "magnifyingglass") }
                                    .tint(AppColor.orange)
                            }
                        }
                }
                if FeatureSwitch.scooterConnect {
                    NavigationLink { ScooterConnectView() } label: {
                        infoRow(icon: "dot.radiowaves.left.and.right", title: featureText("Roller verbinden", "Connect scooter"),
                                subtitle: featureText("Xiaomi/Ninebot über Bluetooth", "Xiaomi/Ninebot via Bluetooth"), tint: AppColor.accent)
                    }
                    .listRowBackground(rowBackground())
                    .listRowSeparatorTint(AppColor.separator)
                }
            } header: {
                Text(vm.scooters.count == 1 ? featureText("Mein Fahrzeug", "My vehicle") : featureText("Meine \(vm.scooters.count) Fahrzeuge", "My \(vm.scooters.count) vehicles"))
                    .font(RVType.section).foregroundColor(AppColor.textPrimary).textCase(nil)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { if let uid = auth.currentUser?.uid { await vm.load(uid: uid) } }
    }

    private var maintenanceRow: some View {
        let due = maintenance.contains { $0.isDue }
        return infoRow(icon: due ? "exclamationmark.triangle.fill" : "checklist", title: featureText("Pflege", "Maintenance"),
                       subtitle: MaintenanceText.summary(maintenance), tint: due ? AppColor.warning : AppColor.accent)
    }

    private func infoRow(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: RVSpacing.m) {
            RVIconTile(icon: icon, tint: tint, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                Text(subtitle).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(2)
            }
        }
        .padding(.vertical, RVSpacing.xs)
    }

    /// Zeilenfläche: leicht durchscheinend über dem Hintergrund; das aktive Fahrzeug trägt links einen Akzentstreifen.
    private func rowBackground(active: Bool = false) -> some View {
        ZStack(alignment: .leading) {
            AppColor.glassTint
            if active { Rectangle().fill(AppColor.pulse).frame(width: 3) }
        }
    }

    /// Antippen macht das Fahrzeug aktiv; alles Weitere steckt im Menü.
    private func vehicleRow(_ scooter: ScooterProfile) -> some View {
        HStack(spacing: RVSpacing.m) {
            Button {
                if let uid = auth.currentUser?.uid { Task { await vm.select(scooter, uid: uid) } }
            } label: {
                HStack(spacing: RVSpacing.m) {
                    thumbnail(scooter)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: RVSpacing.xs) {
                            Text(scooter.displayName).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                            if canShare && rider.isPublic(scooter.id) {
                                Image(systemName: "globe").font(.caption.weight(.semibold)).foregroundColor(AppColor.accent)
                                    .accessibilityLabel(featureText("Öffentlich im Profil", "Public on profile"))
                            }
                        }
                        Text("\(scooter.vehicleCategory.localizedLabel) · \(scooter.brand) \(scooter.model)")
                            .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: RVSpacing.s)
                    Image(systemName: scooter.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundColor(scooter.isSelected ? AppColor.accent : AppColor.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RVPressStyle())
            .accessibilityLabel(scooter.displayName)
            .accessibilityHint(scooter.isSelected ? "" : featureText("Als aktiv wählen", "Set as active"))
            .accessibilityAddTraits(scooter.isSelected ? [.isButton, .isSelected] : .isButton)
            Menu {
                Button { startRename(scooter) } label: { Label(featureText("Name ändern", "Rename"), systemImage: "pencil") }
                Button { pickPhoto(scooter) } label: { Label(featureText("Foto ändern", "Change photo"), systemImage: "camera") }
                if canShare { Button { sharing = scooter } label: { Label(featureText("Im Profil zeigen", "Show on profile"), systemImage: "globe") } }
                if searchEnabled {
                    Button { missingVehicle = scooter } label: { Label(featureText("Als gestohlen melden", "Report stolen"), systemImage: "magnifyingglass") }
                }
                Button(role: .destructive) { pendingDelete = scooter } label: { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(featureText("Mehr zu ", "More for ") + scooter.displayName)
        }
    }

    private func thumbnail(_ scooter: ScooterProfile) -> some View {
        GaragePhoto(local: vm.localPhotos[scooter.id], url: scooter.photoUrl) { image in
            ZStack {
                if let image {
                    image.resizable().scaledToFill()
                } else {
                    AppColor.brandGradient
                    Image(systemName: scooter.vehicleCategory.symbolName).font(.title3.weight(.semibold)).foregroundColor(AppColor.onBrand)
                }
                if vm.uploading.contains(scooter.id) {
                    Color.black.opacity(0.4)
                    ProgressView().tint(.white)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            .contentShape(Rectangle())
        }
    }
}
