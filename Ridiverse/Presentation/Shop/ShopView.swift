import SwiftUI

@MainActor
final class ShopViewModel: ObservableObject {
    @Published var items: [ShopItem] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var vehicleFilter: VehicleCategory?
    /// "Marke Modell" des in der Garage ausgewählten Fahrzeugs (für passendes Zubehör).
    @Published var selectedModelLabel: String?

    private let shop = ShopRepository()
    private let garage = GarageRepository()
    private var didApplyGarageSelection = false

    func load(user: User) async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }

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
            items = try await shop.getItems(category: nil, forModel: selectedModelLabel, vehicleCategory: vehicleFilter)
        } catch {
            loadError = error.localizedDescription
        }
    }

    func setFilter(_ category: VehicleCategory?, user: User) async {
        vehicleFilter = category
        await load(user: user)
    }
}

struct ShopView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = ShopViewModel()
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.backgroundDark.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Shop")
                        .font(.largeTitle.bold())
                        .foregroundColor(AppColor.onDark)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            RidiverseChip(title: "Alle", isSelected: vm.vehicleFilter == nil, onDark: false) {
                                if let user = auth.currentUser { Task { await vm.setFilter(nil, user: user) } }
                            }
                            ForEach(VehicleCategory.allCases) { category in
                                RidiverseChip(title: category.germanLabel, isSelected: vm.vehicleFilter == category, onDark: false) {
                                    if let user = auth.currentUser { Task { await vm.setFilter(category, user: user) } }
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
