import SwiftUI

@MainActor
final class RepairViewModel: ObservableObject {
    @Published var entries: [RepairEntry] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var query = ""
    @Published var vehicleFilter: VehicleCategory?

    // Fehlercode-Suche
    @Published var lookupCategory: VehicleCategory = .eScooter
    @Published var lookupBrand = ""
    @Published var lookupModel = ""
    @Published var lookupCode = ""
    @Published var isLookingUp = false
    @Published var lookupResult: RepairEntry?
    @Published var lookupError: String?

    private let repo = RepairRepository()
    private let garage = GarageRepository()
    private var didPrefill = false

    func prefill(user: User) async {
        guard !didPrefill else { return }
        didPrefill = true
        if let selected = (try? await garage.getScooters(ownerUid: user.uid))?.first(where: { $0.isSelected }) {
            lookupCategory = selected.vehicleCategory
            lookupBrand = selected.brand
            lookupModel = selected.model
            vehicleFilter = selected.vehicleCategory
        } else if let first = user.vehicleCategories.first {
            lookupCategory = first
            vehicleFilter = first
        }
    }

    func search() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            entries = try await repo.search(query: query, vehicleCategory: vehicleFilter)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func lookup() async {
        let brand = lookupBrand.trimmingCharacters(in: .whitespaces)
        let model = lookupModel.trimmingCharacters(in: .whitespaces)
        let code = lookupCode.trimmingCharacters(in: .whitespaces)
        guard !brand.isEmpty, !model.isEmpty, !code.isEmpty else { return }
        isLookingUp = true
        lookupError = nil
        lookupResult = nil
        defer { isLookingUp = false }
        do {
            lookupResult = try await repo.lookupErrorCode(vehicleCategory: lookupCategory, brand: brand, model: model, errorCode: code)
        } catch {
            lookupError = error.localizedDescription
        }
    }
}

struct RepairView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = RepairViewModel()
    @State private var mode: Mode = .lookup

    enum Mode: String, CaseIterable, Identifiable {
        case lookup = "Fehlercode"
        case database = "Datenbank"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Reparatur")
                        .font(.largeTitle.bold())
                        .foregroundColor(AppColor.onDark)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                    Picker("Bereich", selection: $mode) {
                        ForEach(Mode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)

                    switch mode {
                    case .lookup: lookupSection
                    case .database: databaseSection
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            if let user = auth.currentUser { await vm.prefill(user: user) }
            await vm.search()
        }
    }

    // MARK: - Fehlercode nachschlagen

    private var lookupSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Fahrzeugtyp").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onDarkMuted)
                VehicleCategorySingleSelectRow(selected: $vm.lookupCategory)
                RidiverseTextField(label: "Marke", text: $vm.lookupBrand, capitalization: .words)
                RidiverseTextField(label: "Modell", text: $vm.lookupModel, capitalization: .words)
                RidiverseTextField(label: "Fehlercode (z.B. E02)", text: $vm.lookupCode, capitalization: .characters)
                RidiversePrimaryButton(
                    title: "Nachschlagen",
                    isLoading: vm.isLookingUp,
                    isEnabled: !vm.lookupBrand.isEmpty && !vm.lookupModel.isEmpty && !vm.lookupCode.isEmpty
                ) {
                    Task { await vm.lookup() }
                }
                if let error = vm.lookupError {
                    Text(error).font(.footnote).foregroundColor(AppColor.error)
                }
                if let result = vm.lookupResult {
                    RepairEntryCard(entry: result, expanded: true)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Datenbank

    private var databaseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            RidiverseTextField(label: "Fehlercode, Marke oder Modell suchen", text: $vm.query)
                .padding(.horizontal, 20)
                .onChange(of: vm.query) { _ in Task { await vm.search() } }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    RidiverseChip(title: "Alle", isSelected: vm.vehicleFilter == nil, onDark: false) {
                        vm.vehicleFilter = nil
                        Task { await vm.search() }
                    }
                    ForEach(VehicleCategory.allCases) { category in
                        RidiverseChip(title: category.germanLabel, isSelected: vm.vehicleFilter == category, onDark: false) {
                            vm.vehicleFilter = category
                            Task { await vm.search() }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }

            if vm.isLoading && vm.entries.isEmpty {
                ProgressView().tint(AppColor.volt).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = vm.loadError, vm.entries.isEmpty {
                ErrorStateView(message: error) { Task { await vm.search() } }
            } else if vm.entries.isEmpty {
                EmptyStateView(message: "Keine Einträge gefunden. Nutze den Reiter „Fehlercode“, um einen neuen Code nachzuschlagen.", systemImage: "wrench")
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(vm.entries) { entry in
                            RepairEntryCard(entry: entry, expanded: false)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

struct RepairEntryCard: View {
    let entry: RepairEntry
    @State var expanded: Bool

    init(entry: RepairEntry, expanded: Bool) {
        self.entry = entry
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation { expanded.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(entry.errorCode) · \(entry.vehicleCategory.germanLabel) \(entry.brand) \(entry.model)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColor.cyan)
                            .lineLimit(1)
                        Text(entry.title)
                            .font(.headline)
                            .foregroundColor(AppColor.onDark)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .foregroundColor(AppColor.onDarkMuted)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                RidiverseChip(title: entry.difficulty.germanLabel, onDark: false)
                if entry.communityVerified {
                    RidiverseChip(title: "Community-geprüft", isSelected: true)
                } else {
                    RidiverseChip(title: "KI-generiert", onDark: false)
                }
            }

            if expanded {
                if let imageUrl = entry.imageUrl, let url = URL(string: imageUrl), !imageUrl.isEmpty {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().aspectRatio(contentMode: .fill)
                        default:
                            Rectangle().fill(AppColor.surfaceDarkAlt)
                        }
                    }
                    .frame(height: 160)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if !entry.description.isEmpty {
                    Text(entry.description)
                        .font(.subheadline)
                        .foregroundColor(AppColor.onDark)
                }
                ForEach(Array(entry.solutionSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.bold())
                            .foregroundColor(AppColor.onBrand)
                            .frame(width: 22, height: 22)
                            .background(AppColor.brandGradient)
                            .clipShape(Circle())
                        Text(step)
                            .font(.subheadline)
                            .foregroundColor(AppColor.onDark)
                    }
                }
            }
        }
        .padding(14)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
