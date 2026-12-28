import SwiftUI

struct ClubsView: View {
    @StateObject private var model = ClubsViewModel()
    @State private var query = ""
    @State private var showCreate = false
    @AppStorage("clubs.homeCity") private var homeCity = ""
    @State private var editingCity = false
    @State private var cityDraft = ""
    @EnvironmentObject private var auth: AuthViewModel

    private var isSearching: Bool { query.trimmingCharacters(in: .whitespaces).count >= 2 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                RVSearchField(placeholder: featureText("Name oder Stadt", "Name or city"), text: $query)
                if let error = model.error, !(model.popular.isEmpty && model.newest.isEmpty) { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if isSearching { searchResults } else { overview }
                if showsClubs { InlineAdSlot(place: .clubs) }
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
        .toast($model.notice, isError: model.noticeIsError)
        .sheet(isPresented: $showCreate, onDismiss: { Task { await load() } }) { NavigationStack { CreateClubView() } }
        .alert(featureText("Heimatort", "Home town"), isPresented: $editingCity) {
            TextField(featureText("Stadt", "City"), text: $cityDraft)
            Button(featureText("Speichern", "Save")) { homeCity = cityDraft.trimmingCharacters(in: .whitespaces); Task { await load() } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        }
        .task { await load() }
        .refreshable { await load() }
        .task(id: query) { await model.search(query) }
    }

    private func load() async {
        model.homeCity = homeCity
        model.categories = auth.currentUser?.vehicleCategories ?? []
        await model.load()
    }

    @ViewBuilder private var overview: some View {
        homeHint
        row(featureText("Meine Clubs", "My clubs"), model.mine)
        row(featureText("Offene Anfragen", "Open requests"), model.openRequests)
        row(featureText("Passt zu dir", "For you"), model.suggestions.map { $0.club }, reasons: reasons)
        row(featureText("In deiner Nähe", "Near you"), model.nearby)
        row(featureText("Beliebt", "Popular"), model.popular)
        row(featureText("Neu", "New"), model.newest)
        if model.popular.isEmpty && model.newest.isEmpty { emptyOverview }
    }

    private var reasons: [String: String] {
        Dictionary(model.suggestions.map { ($0.id, $0.reason) }, uniquingKeysWith: { first, _ in first })
    }

    @ViewBuilder private var emptyOverview: some View {
        if model.loading {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.xxl)
        } else if let error = model.error {
            ClubEmptyState(icon: "wifi.exclamationmark", text: error,
                           actionTitle: featureText("Erneut versuchen", "Try again")) { Task { await load() } }
        } else {
            ClubEmptyState(icon: "person.3.fill", text: featureText("Noch gibt es keine Clubs. Gründe den ersten!", "There are no clubs yet. Found the first one!"),
                           actionTitle: featureText("Club gründen", "Found a club")) { showCreate = true }
        }
    }

    @ViewBuilder private var searchResults: some View {
        ForEach(model.results) { club in card(club, width: nil) }
        if model.searching {
            ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.vertical, RVSpacing.m)
        } else if model.searchFailed {
            ClubEmptyState(icon: "wifi.exclamationmark", text: featureText("Die Suche hat nicht geklappt. Prüfe deine Verbindung.", "The search did not work. Check your connection."),
                           actionTitle: featureText("Erneut versuchen", "Try again")) { Task { await model.search(query) } }
        } else if model.results.isEmpty {
            ClubEmptyState(icon: "magnifyingglass", text: featureText("Kein Club gefunden. Versuche es mit einer Stadt oder Marke – oder gründe selbst einen.", "No club found. Try a city or a brand – or found one yourself."),
                           actionTitle: featureText("Club gründen", "Found a club")) { showCreate = true }
        }
    }

    /// Werbung nur unter echten Clubs, nie auf einer leeren Seite.
    private var showsClubs: Bool {
        isSearching ? !model.results.isEmpty : !(model.popular.isEmpty && model.newest.isEmpty)
    }

    /// Der Heimatort bleibt nur auf diesem Gerät.
    private var homeHint: some View {
        Button { cityDraft = homeCity; editingCity = true } label: {
            HStack(spacing: RVSpacing.m) {
                Image(systemName: "mappin.and.ellipse").foregroundColor(AppColor.accent)
                Text(homeCity.isEmpty ? featureText("Heimatort setzen, um Clubs in deiner Nähe zu sehen", "Set your home town to see clubs near you")
                                      : featureText("Heimatort: ", "Home town: ") + homeCity)
                    .font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.leading).lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.l)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
    }

    private func card(_ club: Club, width: CGFloat?, reason: String? = nil) -> some View {
        ClubCard(club: club, state: model.state(of: club), join: { Task { await model.join(club) } }, width: width, pending: model.pending.contains(club.id), reason: reason)
    }

    @ViewBuilder private func row(_ title: String, _ clubs: [Club], reasons: [String: String] = [:]) -> some View {
        if !clubs.isEmpty {
            VStack(alignment: .leading, spacing: RVSpacing.s) {
                HStack {
                    Text(title.uppercased()).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
                    Spacer()
                    NavigationLink {
                        ScrollView {
                            LazyVStack(spacing: RVSpacing.l) { ForEach(clubs) { club in card(club, width: nil, reason: reasons[club.id]) } }.padding(RVSpacing.l)
                        }
                        .background(RVBackdrop()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                        .toast($model.notice, isError: model.noticeIsError)
                    } label: {
                        Text(featureText("Alle", "All") + " ›").font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: RVSpacing.m) { ForEach(clubs) { club in card(club, width: 272, reason: reasons[club.id]) } }
                }
            }
        }
    }
}
