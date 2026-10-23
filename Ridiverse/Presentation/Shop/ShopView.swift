import SwiftUI

@MainActor
final class ShopViewModel: ObservableObject {
    @Published var items: [ShopItem] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var vehicleFilter: VehicleCategory?
    @Published var searchQuery = ""
    @Published var searchModelLabel: String?
    @Published var modelSuggestions: [ScooterModel] = []
    @Published var selectedCategory: String?
    /// "Marke Modell" des in der Garage ausgewählten Fahrzeugs (für passendes Zubehör).
    @Published var selectedModelLabel: String?

    private let shop = ShopRepository()
    private let garage = GarageRepository()
    private let modelRepository = ScooterModelRepository()
    private var didApplyGarageSelection = false
    private var allModels: [ScooterModel] = []
    private var loadedItems: [ShopItem] = []

    func load(user: User) async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        if allModels.isEmpty {
            allModels = (try? await modelRepository.getModels()) ?? []
            updateSuggestions()
        }

        if !didApplyGarageSelection {
            didApplyGarageSelection = true
            if let selected = (try? await garage.getScooters(ownerUid: user.uid))?.first(where: { $0.isSelected }) {
                vehicleFilter = selected.vehicleCategory
                selectedModelLabel = "\(selected.brand) \(selected.model)"
            } else if let first = user.vehicleCategories.first {
                vehicleFilter = first
            }
        }
        do {
            loadedItems = try await shop.getItems(category: selectedCategory, forModel: searchModelLabel ?? selectedModelLabel, vehicleCategory: vehicleFilter)
            publishItems()
        } catch {
            loadError = error.localizedDescription
        }
    }

    func setFilter(_ category: VehicleCategory?, user: User) async {
        vehicleFilter = category
        updateSuggestions()
        await load(user: user)
    }

    func setSearchQuery(_ text: String, user: User) async {
        searchQuery = text
        let clearedModel = searchModelLabel.map { text.caseInsensitiveCompare($0) != .orderedSame } ?? false
        if clearedModel { searchModelLabel = nil }
        updateSuggestions()
        if clearedModel { await load(user: user) } else { publishItems() }
    }

    func selectModel(_ model: ScooterModel, user: User) async {
        let label = "\(model.brand) \(model.model)"
        searchModelLabel = label
        searchQuery = label
        modelSuggestions = []
        if vehicleFilter != nil && vehicleFilter != model.vehicleCategory { vehicleFilter = model.vehicleCategory }
        await load(user: user)
    }

    func selectCategory(_ category: String?, user: User) async {
        selectedCategory = category
        await load(user: user)
    }

    func clearSearch(user: User) async {
        searchQuery = ""
        searchModelLabel = nil
        modelSuggestions = []
        await load(user: user)
    }

    private func updateSuggestions() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, searchModelLabel == nil else { modelSuggestions = []; return }
        modelSuggestions = allModels
            .filter { vehicleFilter == nil || $0.vehicleCategory == vehicleFilter }
            .filter { "\($0.brand) \($0.model)".localizedCaseInsensitiveContains(query) }
            .prefix(8).map { $0 }
    }

    private func publishItems() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, searchModelLabel == nil else { items = loadedItems; return }
        items = loadedItems.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
                $0.description.localizedCaseInsensitiveContains(query) ||
                $0.compatibleModels.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }
}

struct ShopView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = ShopViewModel()
    @Environment(\.openURL) private var openURL
    @State private var showAdd = false
    @State private var addMessage: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Shop")
                            .font(.largeTitle.bold())
                            .foregroundColor(AppColor.onDark)
                        Spacer()
                        // Nur mit Verifizierungs-Häkchen (der Server prüft das zusätzlich).
                        if auth.currentUser?.isVerified == true {
                            Button("Produkt hinzufügen") { showAdd = true }
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(AppColor.onBrand)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(AppColor.brandGradient)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                    if let user = auth.currentUser {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass").foregroundColor(AppColor.onDarkMuted)
                                TextField("Modell oder Produkt suchen", text: Binding(
                                    get: { vm.searchQuery },
                                    set: { value in Task { await vm.setSearchQuery(value, user: user) } }
                                ))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .focused($searchFocused)
                                if !vm.searchQuery.isEmpty {
                                    Button {
                                        Task {
                                            await vm.clearSearch(user: user)
                                            searchFocused = false
                                        }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(AppColor.onDarkMuted)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(AppColor.surfaceDark)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            if !vm.modelSuggestions.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(vm.modelSuggestions) { model in
                                        Button {
                                            Task {
                                                await vm.selectModel(model, user: user)
                                                searchFocused = false
                                            }
                                        } label: {
                                            HStack {
                                                Text("\(model.brand) \(model.model)").foregroundColor(AppColor.onDark)
                                                Spacer()
                                                Text(model.vehicleCategory.localizedLabel).font(.caption).foregroundColor(AppColor.onDarkMuted)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 10)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .background(AppColor.surfaceDark)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            if let model = vm.searchModelLabel ?? vm.selectedModelLabel {
                                Text(vm.searchModelLabel == nil ? "Passendes Zubehör für \(model) (aus deiner Garage)" : "Passend für \(model)")
                                    .font(.footnote).foregroundColor(AppColor.onDarkMuted)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            RidiverseChip(title: "Alle", isSelected: vm.vehicleFilter == nil, onDark: false) {
                                if let user = auth.currentUser { Task { await vm.setFilter(nil, user: user) } }
                            }
                            ForEach(VehicleCategory.allCases) { category in
                                RidiverseChip(title: category.localizedLabel, isSelected: vm.vehicleFilter == category, onDark: false) {
                                    if let user = auth.currentUser { Task { await vm.setFilter(category, user: user) } }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            RidiverseChip(title: "Alle Kategorien", isSelected: vm.selectedCategory == nil, onDark: false) {
                                if let user = auth.currentUser { Task { await vm.selectCategory(nil, user: user) } }
                            }
                            ForEach(["Ersatzteile", "Zubehör", "Werkzeug", "Schutzausrüstung"], id: \.self) { category in
                                RidiverseChip(title: category, isSelected: vm.selectedCategory == category, onDark: false) {
                                    if let user = auth.currentUser { Task { await vm.selectCategory(category, user: user) } }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    if vm.isLoading && vm.items.isEmpty {
                        ProgressView().tint(AppColor.volt).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = vm.loadError, vm.items.isEmpty {
                        ErrorStateView(message: error) {
                            if let user = auth.currentUser { Task { await vm.load(user: user) } }
                        }
                    } else if vm.items.isEmpty {
                        EmptyStateView(message: "Für diese Auswahl gibt es noch keine Angebote.", systemImage: "cart")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(vm.items) { item in
                                    card(item)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            if let user = auth.currentUser { await vm.load(user: user) }
        }
        .sheet(isPresented: $showAdd) {
            AddProductSheet { message in
                addMessage = message
                if let user = auth.currentUser { Task { await vm.load(user: user) } }
            }
        }
        .toast($addMessage)
    }

    private func card(_ item: ShopItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let imageUrl = item.imageUrl, let url = URL(string: imageUrl), !imageUrl.isEmpty {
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
            HStack(alignment: .top) {
                Text(item.title)
                    .font(.headline)
                    .foregroundColor(AppColor.onDark)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if !item.priceLabel.isEmpty {
                    Text(item.priceLabel)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(AppColor.volt)
                        .lineLimit(1)
                }
            }
            if !item.description.isEmpty {
                Text(item.description)
                    .font(.footnote)
                    .foregroundColor(AppColor.onDarkMuted)
                    .lineLimit(4)
            }
            if let url = URL(string: item.affiliateUrl), !item.affiliateUrl.isEmpty {
                RidiverseSecondaryButton(title: "Zum Angebot") { openURL(url) }
            }
        }
        .padding(14)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct AddProductSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onDone: (String) -> Void

    @State private var title = ""
    @State private var description = ""
    @State private var price = ""
    @State private var link = ""
    @State private var image = ""
    @State private var category = "Zubehör"
    @State private var vehicle: VehicleCategory = .eScooter
    @State private var isSaving = false
    @State private var errorText: String?

    private let categories = ["Ersatzteile", "Zubehör", "Werkzeug", "Schutzausrüstung"]

    private var valid: Bool {
        title.trimmingCharacters(in: .whitespaces).count >= 3 && Self.httpsURL(link).count > 8
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        RidiverseTextField(label: "Titel", text: $title, capitalization: .sentences)
                        RidiverseTextField(label: "Beschreibung (optional)", text: $description, capitalization: .sentences)
                        RidiverseTextField(label: "Preis, z. B. 29,99 €", text: $price)
                        RidiverseTextField(label: "Link zum Angebot (https://…)", text: $link, keyboardType: .URL)
                        RidiverseTextField(label: "Bild-Link (optional, https://…)", text: $image, keyboardType: .URL)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(categories, id: \.self) { c in
                                    RidiverseChip(title: c, isSelected: category == c, onDark: false) { category = c }
                                }
                            }
                        }
                        VehicleCategorySingleSelectRow(selected: $vehicle)
                        if let errorText {
                            Text(errorText).font(.footnote).foregroundColor(AppColor.error)
                        }
                        RidiversePrimaryButton(title: "Hinzufügen", isLoading: isSaving, isEnabled: valid) {
                            Task { await save() }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Produkt hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func save() async {
        isSaving = true
        errorText = nil
        defer { isSaving = false }
        do {
            try await ShopRepository().addItem(
                title: title.trimmingCharacters(in: .whitespaces),
                description: description.trimmingCharacters(in: .whitespaces),
                category: category,
                priceLabel: price.trimmingCharacters(in: .whitespaces),
                affiliateUrl: Self.httpsURL(link),
                imageUrl: Self.httpsURL(image),
                vehicleCategory: vehicle
            )
            onDone("Produkt hinzugefügt.")
            dismiss()
        } catch {
            let ns = error as NSError
            // Functions-Fehlercode 5 = NOT_FOUND: die Server-Funktion ist (noch) nicht veröffentlicht.
            errorText = ns.code == 5
                ? "Der Server-Dienst zum Hinzufügen ist noch nicht eingerichtet. Bitte später erneut versuchen."
                : error.localizedDescription
        }
    }

    /// Ergänzt fehlendes https:// und vereinheitlicht die Schreibweise; leer bleibt leer.
    static func httpsURL(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return "" }
        let lower = value.lowercased()
        if lower.hasPrefix("https://") { return "https://" + value.dropFirst(8) }
        if lower.hasPrefix("http://") { return "https://" + value.dropFirst(7) }
        return "https://" + value
    }
}
