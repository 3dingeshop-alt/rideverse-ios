import SwiftUI

/// Werkstatt → „Vermisst“: eigene Suche und gesuchte Fahrzeuge im Umkreis.
@MainActor
final class VehicleSearchListViewModel: ObservableObject {
    @Published var overview = VehicleSearchOverview()
    @Published var isLoading = false
    @Published var error: String?
    @Published var locationMissing = false

    private let repository = VehicleSearchRepository()
    private let location = CurrentLocationOnce()

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        let position = await location.fetch()
        locationMissing = position == nil
        do {
            overview = try await repository.overview(latitude: position?.coordinate.latitude, longitude: position?.coordinate.longitude)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct VehicleSearchListView: View {
    @StateObject private var vm = VehicleSearchListViewModel()
    @State private var showForm = false

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.m) {
                if let error = vm.error {
                    ErrorStateView(message: error) { Task { await vm.load() } }
                } else {
                    content
                }
            }
            .padding(.top, RVSpacing.m)
            .padding(.bottom, 90)
        }
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .sheet(isPresented: $showForm) {
            VehicleSearchFormView(prefill: nil) { Task { await vm.load() } }
        }
    }

    @ViewBuilder private var content: some View {
        if let mine = vm.overview.mine {
            RVSectionHeader(title: featureText("Deine Suche", "Your search"))
            RVGroup { row(mine) }
        } else {
            Button { showForm = true } label: {
                Text(featureText("Mein Fahrzeug ist weg", "My vehicle is gone"))
                    .font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(AppColor.brandGradient, in: Capsule())
            }
            .buttonStyle(RVPressStyle())
            .padding(.horizontal, RVSpacing.l)
        }

        if !vm.overview.reported.isEmpty {
            RVSectionHeader(title: featureText("Gemeldet – bitte prüfen", "Reported – please review"))
            RVGroup { rows(vm.overview.reported) }
        }

        RVSectionHeader(title: featureText("Vermisst in deiner Nähe", "Missing near you"))
        if vm.isLoading && vm.overview.nearby.isEmpty {
            ProgressView().tint(AppColor.accent).padding(RVSpacing.xl)
        } else if vm.locationMissing {
            note(featureText("Erlaube den Standort, um Suchen in deiner Nähe zu sehen.", "Allow location access to see searches near you."))
        } else if vm.overview.nearby.isEmpty {
            note(featureText("Zurzeit wird in deiner Nähe nichts gesucht.", "Nothing is being searched near you right now."))
        } else {
            RVGroup { rows(vm.overview.nearby) }
        }
    }

    private func rows(_ items: [VehicleSearchSummary]) -> some View {
        ForEach(items) { item in
            row(item)
            if item.id != items.last?.id { RVDivider() }
        }
    }

    private func row(_ item: VehicleSearchSummary) -> some View {
        NavigationLink {
            VehicleSearchDetailView(searchId: item.id) { Task { await vm.load() } }
        } label: {
            HStack(spacing: RVSpacing.m) {
                Group {
                    if let image = item.thumbnail { Image(uiImage: image).resizable().scaledToFill() }
                    else { Image(systemName: "magnifyingglass").foregroundColor(AppColor.textSecondary) }
                }
                .frame(width: 60, height: 60)
                .background(AppColor.surfaceRaised)
                .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                .contentShape(Rectangle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    Text(subtitle(item)).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(2)
                    if item.hintCount > 0 {
                        Text(featureText("Hinweise", "Tips") + ": \(item.hintCount)").font(.caption.weight(.semibold)).foregroundColor(AppColor.accent)
                    }
                    if item.status == "hidden" {
                        Text(featureText("Wird geprüft", "Under review")).font(.caption.weight(.semibold)).foregroundColor(AppColor.error)
                    }
                }
                Spacer(minLength: RVSpacing.s)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            }
            .padding(.horizontal, RVSpacing.m).padding(.vertical, RVSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subtitle(_ item: VehicleSearchSummary) -> String {
        var parts: [String] = []
        if let meters = item.distanceMeters { parts.append("\(max(1, meters / 1000)) km") }
        parts.append(item.place)
        parts.append(item.lastSeenAt.formatted(date: .abbreviated, time: .omitted))
        return parts.joined(separator: " · ")
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary)
            .multilineTextAlignment(.center).padding(.horizontal, RVSpacing.xxl).padding(.vertical, RVSpacing.l)
    }
}
