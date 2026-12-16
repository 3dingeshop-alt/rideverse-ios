import SwiftUI

/// Clubs: Suche, „Beliebt“, „Neu“ und meine Clubs. Der Server hält Mitglieder und Zähler (siehe `ClubRepository`).
@MainActor final class ClubsViewModel: ObservableObject {
    @Published var popular: [Club] = []
    @Published var newest: [Club] = []
    @Published var results: [Club] = []
    @Published var roles: [String: String] = [:]
    @Published var requested: Set<String> = []
    @Published var loading = false
    @Published var error: String?
    private let repo = ClubRepository()

    var mine: [Club] { (popular + newest).reduce(into: [Club]()) { list, club in if roles[club.id] != nil, !list.contains(where: { $0.id == club.id }) { list.append(club) } } }

    func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            async let loadedPopular = repo.popular()
            async let loadedNewest = repo.newest()
            async let loadedMine = repo.mine()
            popular = try await loadedPopular
            newest = try await loadedNewest
            let state = try await loadedMine
            roles = state.roles; requested = state.requested
        } catch { self.error = error.clubMessage }
    }

    func search(_ text: String) async {
        let needle = text.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { results = []; return }
        results = (try? await repo.search(needle)) ?? []
    }

    func join(_ club: Club) async {
        do {
            let status = try await repo.join(club.id)
            if status == "requested" { requested.insert(club.id) } else { roles[club.id] = "MEMBER" }
            await load()
        } catch { self.error = error.clubMessage }
    }

    func state(of club: Club) -> ClubJoinState {
        if roles[club.id] != nil { return .member }
        if requested.contains(club.id) { return .requested }
        return club.joinPolicy == .open ? .canJoin : .canRequest
    }
}

enum ClubJoinState { case member, requested, canJoin, canRequest }

struct ClubsView: View {
    @StateObject private var model = ClubsViewModel()
    @State private var query = ""
    @State private var showCreate = false
    @AppStorage("clubs.homeCity") private var homeCity = ""
    @State private var editingCity = false
    @State private var cityDraft = ""
    @State private var nearby: [Club] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                RVSearchField(placeholder: featureText("Name oder Stadt", "Name or city"), text: $query)
                if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    if model.results.isEmpty {
                        Text(featureText("Kein Club gefunden.", "No club found.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    ForEach(model.results) { club in card(club, width: nil) }
                } else {
                    homeHint
                    if !model.mine.isEmpty { row(featureText("Meine Clubs", "My clubs"), model.mine) }
                    if !nearby.isEmpty { row(featureText("In deiner Nähe", "Near you"), nearby) }
                    row(featureText("Beliebt", "Popular"), model.popular)
                    row(featureText("Neu", "New"), model.newest)
                    if !model.loading && model.popular.isEmpty && model.newest.isEmpty && model.error == nil {
                        Text(featureText("Noch gibt es keine Clubs. Gründe den ersten!", "There are no clubs yet. Found the first one!"))
                            .font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Clubs", "Clubs"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showCreate = true } label: { Image(systemName: "plus.circle.fill").foregroundColor(AppColor.accent) }
                    .accessibilityLabel(featureText("Club gründen", "Found a club"))
            }
        }
        .sheet(isPresented: $showCreate, onDismiss: { Task { await model.load() } }) { NavigationStack { CreateClubView() } }
        .alert(featureText("Heimatort", "Home town"), isPresented: $editingCity) {
            TextField(featureText("Stadt", "City"), text: $cityDraft)
            Button(featureText("Speichern", "Save")) { homeCity = cityDraft.trimmingCharacters(in: .whitespaces); Task { await loadNearby() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
        .task { await model.load(); await loadNearby() }
        .refreshable { await model.load(); await loadNearby() }
        .onChange(of: query) { text in Task { await model.search(text) } }
    }

    private func loadNearby() async {
        let town = homeCity.lowercased()
        guard town.count >= 2 else { nearby = []; return }
        let found = (try? await ClubRepository().search(homeCity)) ?? []
        nearby = found.filter { $0.city.lowercased().hasPrefix(town) }
    }

    /// Der Heimatort bleibt nur auf diesem Gerät.
    private var homeHint: some View {
        Button { cityDraft = homeCity; editingCity = true } label: {
            HStack(spacing: RVSpacing.m) {
                Image(systemName: "mappin.and.ellipse").foregroundColor(AppColor.accent)
                Text(homeCity.isEmpty ? featureText("Heimatort setzen, um Clubs in deiner Nähe zu sehen", "Set your home town to see clubs near you")
                                      : featureText("Heimatort: ", "Home town: ") + homeCity)
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.l)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
    }

    private func card(_ club: Club, width: CGFloat?) -> some View {
        ClubCard(club: club, state: model.state(of: club), join: { Task { await model.join(club) } }, width: width)
    }

    @ViewBuilder private func row(_ title: String, _ clubs: [Club]) -> some View {
        if !clubs.isEmpty {
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                HStack {
                    Text(title.uppercased()).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
                    Spacer()
                    NavigationLink {
                        ScrollView {
                            LazyVStack(spacing: RVSpacing.l) { ForEach(clubs) { club in card(club, width: nil) } }.padding(RVSpacing.l)
                        }
                        .background(RVBackdrop()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Text(featureText("Alle", "All") + " ›").font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: RVSpacing.m) { ForEach(clubs) { club in card(club, width: 272) } }
                }
            }
        }
    }
}
