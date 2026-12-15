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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                RVSearchField(placeholder: featureText("Name oder Stadt", "Name or city"), text: $query)
                if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    if model.results.isEmpty {
                        Text(featureText("Kein Club gefunden.", "No club found.")).font(.subheadline).foregroundColor(AppColor.textSecondary)
                    }
                    ForEach(model.results) { club in clubRow(club) }
                } else {
                    if !model.mine.isEmpty { section(featureText("Meine Clubs", "My clubs"), model.mine) }
                    section(featureText("Beliebt", "Popular"), model.popular)
                    section(featureText("Neu", "New"), model.newest)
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
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: query) { text in Task { await model.search(text) } }
    }

    private func section(_ title: String, _ clubs: [Club]) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(title.uppercased()).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
            ForEach(clubs) { club in clubRow(club) }
        }
    }

    private func clubRow(_ club: Club) -> some View {
        NavigationLink { ClubDetailView(clubId: club.id) } label: {
            HStack(spacing: RVSpacing.m) {
                ClubLogo(club: club, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(club.name).font(.headline).foregroundColor(AppColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                    Text([club.city, featureText("\(club.memberCount) Mitglieder", "\(club.memberCount) members")].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                stateBadge(model.state(of: club))
            }
            .padding(RVSpacing.m)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
        }
        .buttonStyle(RVPressStyle(scale: 0.98))
    }

    @ViewBuilder private func stateBadge(_ state: ClubJoinState) -> some View {
        switch state {
        case .member: Text(featureText("Mitglied", "Member")).font(.caption.weight(.bold)).foregroundColor(AppColor.accent)
        case .requested: Text(featureText("Angefragt", "Requested")).font(.caption.weight(.bold)).foregroundColor(AppColor.textSecondary)
        case .canJoin, .canRequest: Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
        }
    }
}

/// Rundes Logo mit Anfangsbuchstaben (Bilder gibt es erst in einer späteren Fassung).
struct ClubLogo: View {
    let club: Club
    var size: CGFloat = 48
    var body: some View {
        Text(club.initials)
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundColor(AppColor.accent)
            .frame(width: size, height: size)
            .background(AppColor.accentSoft, in: Circle())
            .accessibilityHidden(true)
    }
}
