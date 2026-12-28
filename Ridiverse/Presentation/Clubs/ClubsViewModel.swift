import SwiftUI

/// Clubs: Suche, Vorschläge, „Beliebt“, „Neu“, meine Clubs und offene Anfragen. Der Server hält Mitglieder und Zähler (siehe `ClubRepository`).
@MainActor final class ClubsViewModel: ObservableObject {
    @Published var popular: [Club] = []
    @Published var newest: [Club] = []
    @Published var results: [Club] = []
    @Published var nearby: [Club] = []
    /// Clubs passend zu Garage und Heimatort, mit Begründung.
    @Published private(set) var suggestions: [ClubSuggestion] = []
    @Published var roles: [String: String] = [:]
    @Published var requested: Set<String> = []
    @Published var loading = false
    @Published private(set) var searching = false
    @Published private(set) var searchFailed = false
    @Published var error: String?
    /// Kurze Rückmeldung nach Beitritt oder Anfrage.
    @Published var notice: String?
    @Published private(set) var noticeIsError = false
    /// Beitritte, die noch auf den Server warten.
    @Published var pending: Set<String> = []
    /// Meine oder angefragte Clubs, die weder unter „Beliebt“ noch unter „Neu“ stehen.
    @Published private var others: [Club] = []
    /// Fahrzeugarten aus dem Profil und Heimatort; setzt die Ansicht vor dem Laden.
    var categories: [VehicleCategory] = []
    var homeCity = ""
    /// Zuletzt fertig gesuchter und gerade gesuchter Text; eine ältere Antwort überschreibt nie eine neuere.
    private var lastNeedle: String?
    private var activeNeedle = ""
    private let repo = ClubRepository()

    private var known: [Club] {
        var seen = Set<String>()
        return (popular + newest + nearby + results + others).filter { seen.insert($0.id).inserted }
    }
    var mine: [Club] { known.filter { roles[$0.id] != nil } }
    var openRequests: [Club] { known.filter { roles[$0.id] == nil && requested.contains($0.id) } }

    func load() async {
        let uid = repo.myUid
        loading = true; error = nil
        defer { loading = false }
        do {
            async let loadedPopular = repo.popular()
            async let loadedNewest = repo.newest()
            async let loadedMine = repo.mine()
            popular = try await loadedPopular
            newest = try await loadedNewest
            let state = try await loadedMine
            // Inzwischen ab- oder umgemeldet: Diese Mitgliedschaften gehören einem anderen Konto.
            guard uid == repo.myUid else { return }
            // Noch laufende Beitritte nicht durch einen älteren Serverstand überschreiben.
            var nextRoles = state.roles, nextRequested = state.requested
            for id in pending {
                if let role = roles[id] { nextRoles[id] = role }
                if requested.contains(id) { nextRequested.insert(id) }
            }
            roles = nextRoles; requested = nextRequested
            let listed = Set((popular + newest).map(\.id))
            others = await repo.clubs(ids: Set(roles.keys).union(requested).subtracting(listed).sorted())
        } catch { self.error = error.clubMessage }
        // Die Listen stehen; der Rest füllt sich ohne Ladeanzeige nach.
        loading = false
        await loadNearby()
        await loadSuggestions()
    }

    func loadNearby() async {
        let town = homeCity.trimmingCharacters(in: .whitespaces)
        guard town.count >= 2 else { nearby = []; return }
        // Ohne Netz bleibt der letzte Stand stehen, solange er zum Ort passt.
        let found = (try? await repo.search(town)) ?? nearby
        nearby = found.filter { $0.city.lowercased().hasPrefix(town.lowercased()) }
    }

    func loadSuggestions() async {
        var garage: [ScooterProfile] = []
        if let uid = repo.myUid {
            let store = GarageRepository()
            garage = await store.cachedScooters(ownerUid: uid)
            if garage.isEmpty { garage = (try? await store.getScooters(ownerUid: uid)) ?? [] }
        }
        let topics = ClubMatching.topics(garage: garage, categories: categories)
        suggestions = ClubMatching.suggestions(from: known.filter { roles[$0.id] == nil }, topics: topics, homeCity: homeCity)
    }

    /// Erst Treffer aus den geladenen Clubs, nach kurzer Tipppause zusätzlich vom Server. Läuft in `.task(id:)`; neuer Text bricht ab.
    func search(_ text: String) async {
        let needle = text.trimmingCharacters(in: .whitespaces)
        activeNeedle = needle
        guard needle.count >= 2 else { results = []; searching = false; searchFailed = false; lastNeedle = nil; return }
        guard needle != lastNeedle else { return }
        lastNeedle = nil
        searching = true; searchFailed = false
        results = ClubMatching.ranked(known, query: needle)
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        do {
            var found = try await repo.search(needle)
            // Der Server findet nur Wortanfänge von Name und Stadt; bei mehreren Wörtern deshalb auch einzeln suchen („Leipzig Simson“).
            let words = needle.split(separator: " ").map { String($0) }.filter { $0.count >= 3 }
            if needle.contains(" ") {
                for word in words.prefix(2) { found += (try? await repo.search(word)) ?? [] }
            }
            guard !Task.isCancelled, activeNeedle == needle else { return }
            results = ClubMatching.ranked(found + known, query: needle)
            lastNeedle = needle
        } catch {
            guard !Task.isCancelled, activeNeedle == needle else { return }
            searchFailed = true
        }
        searching = false
    }

    /// Sofort als beigetreten bzw. angefragt anzeigen; bei einem Fehler zurücknehmen.
    func join(_ club: Club) async {
        guard !pending.contains(club.id), roles[club.id] == nil, !requested.contains(club.id) else { return }
        pending.insert(club.id); error = nil
        RVHaptic.light()
        if club.joinPolicy == .open { roles[club.id] = "MEMBER" } else { requested.insert(club.id) }
        do {
            let status = try await repo.join(club.id)
            pending.remove(club.id)
            if status == "requested" { roles[club.id] = nil; requested.insert(club.id) } else { requested.remove(club.id); roles[club.id] = "MEMBER" }
            noticeIsError = false
            notice = ClubText.joined(status, name: club.name)
            await load()
        } catch {
            pending.remove(club.id)
            roles[club.id] = nil; requested.remove(club.id)
            // Als Einblendung, weil die Karte weit unter dem Seitenanfang liegen kann.
            noticeIsError = true
            notice = error.clubMessage
        }
    }

    func state(of club: Club) -> ClubJoinState {
        if roles[club.id] != nil { return .member }
        if requested.contains(club.id) { return .requested }
        return club.joinPolicy == .open ? .canJoin : .canRequest
    }
}

enum ClubJoinState { case member, requested, canJoin, canRequest }

enum ClubText {
    /// Rückmeldung nach `joinClub` (`member` oder `requested`).
    static func joined(_ status: String, name: String) -> String {
        status == "requested"
            ? featureText("Anfrage gesendet. Der Gründer von „\(name)“ entscheidet darüber.", "Request sent. The founder of “\(name)” will decide.")
            : featureText("Du bist jetzt Mitglied bei „\(name)“.", "You are now a member of “\(name)”.")
    }
}

/// Leerzustand mit Symbol, kurzem Text und optionalem Knopf.
struct ClubEmptyState: View {
    let icon: String
    let text: String
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: RVSpacing.m) {
            RVIconTile(icon: icon, tint: AppColor.accent, size: 52)
            Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary).multilineTextAlignment(.center)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
                        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                }
                .buttonStyle(RVPressStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RVSpacing.xl)
    }
}
