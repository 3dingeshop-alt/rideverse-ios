import SwiftUI
import PhotosUI

/// Clubseite: Titelbild, Logo und Zahlen, Beitreten, darunter die Reiter Beiträge, Garage, Galerie und Mitglieder.
@MainActor final class ClubDetailModel: ObservableObject {
    @Published var club: Club?
    @Published var members: [ClubMember] = []
    @Published var requests: [ClubMember] = []
    @Published var posts: [ClubPost] = []
    @Published var vehicles: [ClubVehicle] = []
    @Published private(set) var postsFailed = false
    @Published private(set) var vehiclesFailed = false
    @Published private(set) var requestsFailed = false
    @Published var role: String?
    @Published var requested = false
    @Published var loading = true
    @Published var busy = false
    @Published var checkingImage = false
    @Published var error: String?
    @Published var notice: String?
    /// Der Club existiert nicht (mehr).
    @Published var gone = false
    /// Gerade selbst gelöscht: Seite schließen.
    @Published var deleted = false
    /// Erst wenn der Server geantwortet hat, ist klar, ob „Beitreten“ überhaupt passt.
    @Published private(set) var membershipKnown = false
    /// Beitreten, Verlassen oder Zurückziehen läuft noch (die Oberfläche zeigt das Ergebnis schon).
    @Published var pendingMembership = false
    /// Vorläufige Änderung der Mitgliederzahl, bis der Server den neuen Stand liefert.
    @Published var memberDelta = 0
    private let repo = ClubRepository()
    var isOwner: Bool { role == "OWNER" }
    /// Erst nach der Serverbestätigung: vorher gäbe es für Chat und Beiträge noch keine Rechte.
    var isMember: Bool { role != nil && !pendingMembership }
    var myUid: String? { repo.myUid }

    /// `settled`: Beitritt oder Austritt ist bestätigt, die Mitgliederzahl vom Server enthält ihn schon.
    func load(_ id: String, settled: Bool = false) async {
        do {
            guard let club = try await repo.club(id) else { self.club = nil; role = nil; requested = false; gone = true; error = nil; loading = false; return }
            self.club = club
            gone = false
            if settled { memberDelta = 0 }
            let blocked = (try? await SocialRepository().getBlockedUids()) ?? []
            members = try await repo.members(of: id)
            // Scheitert ein Teil, bleibt der alte Stand stehen, und der Reiter sagt es, statt „noch nichts da“ zu behaupten.
            let newPosts = try? await repo.posts(of: id), newVehicles = try? await repo.vehicles(of: id)
            if let newPosts { posts = newPosts.filter { !blocked.contains($0.authorUid) } }
            if let newVehicles { vehicles = newVehicles.filter { !blocked.contains($0.ownerUid) } }
            postsFailed = newPosts == nil
            vehiclesFailed = newVehicles == nil
            let state = try await repo.mine()
            role = state.roles[id]; requested = state.requested.contains(id)
            membershipKnown = true
            error = nil
            if role == "OWNER" {
                let open = try? await repo.requests(for: id, ownerUid: club.ownerUid)
                if let open { requests = open }
                requestsFailed = open == nil
            } else { requests = []; requestsFailed = false }
        } catch { self.error = error.clubMessage }
        loading = false
    }

    private func run(_ id: String, _ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do { try await action(); await load(id) } catch { self.error = error.clubMessage }
    }

    func join(_ id: String) async {
        let open = club?.joinPolicy == .open
        await membership(id, apply: {
            if open { self.role = "MEMBER"; self.memberDelta = 1 } else { self.requested = true }
        }) {
            let status = try await self.repo.join(id)
            self.notice = ClubText.joined(status, name: self.club?.name ?? "Club")
        }
    }
    func cancelRequest(_ id: String) async { await membership(id, apply: { self.requested = false }) { try await self.repo.cancelRequest(id) } }
    func leave(_ id: String) async {
        await membership(id, apply: { self.role = nil; self.memberDelta = -1 }) { try await self.repo.leave(id) }
    }

    /// Ergebnis sofort anzeigen, dann beim Server nachholen; bei einem Fehler zurücknehmen.
    private func membership(_ id: String, apply: () -> Void, _ action: () async throws -> Void) async {
        guard !pendingMembership else { return }
        let before = (role: role, requested: requested)
        pendingMembership = true; error = nil
        apply()
        RVHaptic.light()
        do {
            try await action()
            await load(id, settled: true)
        } catch {
            role = before.role; requested = before.requested
            self.error = error.clubMessage
        }
        memberDelta = 0
        pendingMembership = false
    }
    func decide(_ id: String, _ person: ClubMember, accept: Bool) async {
        guard !busy else { return }
        await run(id) { try await self.repo.decide(id, uid: person.uid, accept: accept) }
        guard error == nil else { return }
        if !accept { notice = featureText("Anfrage abgelehnt.", "Request declined.") }
        else if members.contains(where: { $0.uid == person.uid }) { notice = featureText("\(person.title) ist jetzt Mitglied.", "\(person.title) is now a member.") }
        else { notice = featureText("Diese Anfrage gibt es nicht mehr.", "This request no longer exists.") }
    }
    func remove(_ id: String, _ uid: String) async { await run(id) { try await self.repo.remove(id, uid: uid) } }
    func deletePost(_ id: String, _ postId: String) async { await run(id) { try await self.repo.deletePost(postId) } }
    func deleteVehicle(_ id: String, _ vehicleId: String) async { await run(id) { try await self.repo.removeVehicle(vehicleId) } }
    func delete(_ id: String) async {
        busy = true
        do { try await repo.delete(id); deleted = true } catch { self.error = error.clubMessage }
        busy = false
    }

    func report(_ type: String, _ itemId: String) async {
        do { try await repo.report(type: type, id: itemId); notice = featureText("Danke, wir prüfen das.", "Thanks, we will check it.") }
        catch { self.error = error.clubMessage }
    }

    func setImage(_ id: String, _ item: PhotosPickerItem, cover: Bool) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            error = featureText("Dieses Bild konnte nicht geladen werden.", "This picture could not be loaded.")
            return
        }
        checkingImage = true
        defer { checkingImage = false }
        await run(id) {
            let url = try await self.repo.upload(image, maxSide: cover ? 1600 : 600)
            try await self.repo.setImages(id, logoUrl: cover ? nil : url, coverUrl: cover ? url : nil)
        }
    }
}

enum ClubTab: CaseIterable, Identifiable {
    case posts, garage, gallery, members
    var id: Self { self }
    var title: String {
        switch self {
        case .posts: return featureText("Beiträge", "Posts")
        case .garage: return featureText("Garage", "Garage")
        case .gallery: return featureText("Galerie", "Gallery")
        case .members: return featureText("Mitglieder", "Members")
        }
    }
}

struct ClubDetailView: View {
    let clubId: String
    @StateObject private var model = ClubDetailModel()
    @Environment(\.dismiss) private var dismiss
    @State private var tab: ClubTab = .posts
    @State private var expanded = false
    @State private var confirmLeave = false
    @State private var confirmDelete = false
    @State private var logoPick: PhotosPickerItem?
    @State private var coverPick: PhotosPickerItem?
    @State private var pickingLogo = false
    @State private var pickingCover = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                if let club = model.club {
                    ClubImage(url: club.coverUrl) { ClubCoverPlaceholder() }.frame(height: 220)
                        .overlay(LinearGradient(colors: [.clear, AppColor.background], startPoint: .center, endPoint: .bottom))
                    content(club).padding(.horizontal, RVSpacing.l).padding(.top, -(RVSpacing.xxxl + RVSpacing.l))
                } else if model.loading {
                    ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.top, RVSpacing.xxxl)
                } else {
                    unavailable
                }
            }
            .padding(.bottom, RVSpacing.xl)
        }
        .background(RVBackdrop())
        .navigationTitle(model.club?.name ?? "Club")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let link = URL(string: "https://cellystudio.de/rideverse/share/club/" + clubId) {
                    ShareLink(item: link, message: Text(model.club?.name ?? "Club")) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel(featureText("Club teilen", "Share club"))
                }
                menu
            }
        }
        .task { await model.load(clubId) }
        .refreshable { await model.load(clubId) }
        .toast($model.notice)
        .onChange(of: model.deleted) { deleted in if deleted { dismiss() } }
        .photosPicker(isPresented: $pickingLogo, selection: $logoPick, matching: .images)
        .photosPicker(isPresented: $pickingCover, selection: $coverPick, matching: .images)
        .onChange(of: logoPick) { item in if let item { Task { await model.setImage(clubId, item, cover: false); logoPick = nil } } }
        .onChange(of: coverPick) { item in if let item { Task { await model.setImage(clubId, item, cover: true); coverPick = nil } } }
        .confirmationDialog(featureText("Club verlassen?", "Leave club?"), isPresented: $confirmLeave, titleVisibility: .visible) {
            Button(featureText("Verlassen", "Leave"), role: .destructive) { Task { await model.leave(clubId) } }
        }
        .confirmationDialog(featureText("Club löschen? Das kann nicht rückgängig gemacht werden.", "Delete club? This cannot be undone."), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(featureText("Löschen", "Delete"), role: .destructive) { Task { await model.delete(clubId) } }
        }
    }

    @ViewBuilder private var unavailable: some View {
        if model.gone {
            ClubEmptyState(icon: "person.3.fill", text: featureText("Dieser Club ist nicht mehr verfügbar.", "This club is no longer available."))
        } else {
            ClubEmptyState(icon: "wifi.exclamationmark", text: model.error ?? featureText("Der Club konnte nicht geladen werden.", "The club could not be loaded."),
                           actionTitle: featureText("Erneut versuchen", "Try again")) { Task { await model.load(clubId) } }
        }
    }

    private func content(_ club: Club) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.l) {
            header(club)
            if !club.description.isEmpty { about(club.description) }
            actionButton(club)
            if model.pendingMembership {
                HStack(spacing: RVSpacing.s) {
                    ProgressView().tint(AppColor.accent)
                    Text(model.role != nil ? featureText("Du bist dabei – wird bestätigt …", "You're in – confirming …")
                                           : featureText("Wird gespeichert …", "Saving …"))
                        .font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
            if model.isMember { ClubMemberArea(clubId: clubId, name: club.name, myUid: model.myUid, isOwner: model.isOwner) }
            if model.isOwner && !model.requests.isEmpty { requestHint }
            if model.checkingImage { ClubImageCheckStatus() }
            if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            Picker("", selection: $tab) { ForEach(ClubTab.allCases) { entry in Text(entry.title).tag(entry) } }.pickerStyle(.segmented)
            ClubTabContent(tab: tab, clubId: clubId, model: model)
        }
    }

    @ViewBuilder private var menu: some View {
        if model.isMember {
            Menu {
                if model.isOwner {
                    Button { pickingLogo = true } label: { Label(featureText("Logo ändern", "Change logo"), systemImage: "person.crop.circle") }
                    Button { pickingCover = true } label: { Label(featureText("Titelbild ändern", "Change cover"), systemImage: "photo") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label(featureText("Club löschen", "Delete club"), systemImage: "trash") }
                } else {
                    Button(role: .destructive) { confirmLeave = true } label: { Label(featureText("Club verlassen", "Leave club"), systemImage: "rectangle.portrait.and.arrow.right") }
                }
            } label: { Image(systemName: "ellipsis.circle").foregroundColor(AppColor.accent) }
        }
    }

    private func header(_ club: Club) -> some View {
        VStack(spacing: RVSpacing.s) {
            ClubLogo(club: club, size: 104).overlay(Circle().stroke(AppColor.pulse, lineWidth: 3))
            Text(club.name).font(.title2.weight(.black)).foregroundColor(AppColor.textPrimary).multilineTextAlignment(.center).lineLimit(2)
            Text([club.city, club.joinPolicy == .open ? featureText("Offen", "Open") : featureText("Auf Anfrage", "By request")].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(1)
            HStack(spacing: 0) {
                stat(max(0, club.memberCount + model.memberDelta), featureText("Mitglieder", "Members")).frame(maxWidth: .infinity)
                stat(club.postCount, featureText("Beiträge", "Posts")).frame(maxWidth: .infinity)
                stat(club.points, featureText("Punkte", "Points")).frame(maxWidth: .infinity)
            }
            .padding(.vertical, RVSpacing.m)
            .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text("\(value)").font(.headline).foregroundColor(AppColor.textPrimary)
            Text(label).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
        }
    }

    private func about(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.body).foregroundColor(AppColor.textPrimary).lineLimit(expanded ? nil : 4)
            if text.count > 160 {
                Button(expanded ? featureText("weniger", "less") : featureText("mehr", "more")) { expanded.toggle() }
                    .font(.subheadline.weight(.bold)).foregroundColor(AppColor.textSecondary)
            }
        }
    }

    /// Damit Gründer offene Anfragen nicht übersehen: führt direkt zum Reiter „Mitglieder“.
    private var requestHint: some View {
        let count = model.requests.count
        return Button { tab = .members } label: {
            RVListRow(icon: "person.badge.plus", title: count == 1 ? featureText("1 offene Anfrage", "1 open request") : featureText("\(count) offene Anfragen", "\(count) open requests"),
                      tint: AppColor.accent)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .buttonStyle(RVPressStyle())
    }

    @ViewBuilder private func actionButton(_ club: Club) -> some View {
        if model.role == nil && model.membershipKnown {
            if model.requested {
                Text(featureText("Deine Anfrage liegt beim Gründer. Nach der Zusage siehst du hier Chat und Ausfahrten.", "Your request is with the founder. Once accepted, you will see chat and rides here."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                bigButton(featureText("Anfrage zurückziehen", "Withdraw request"), filled: false) { Task { await model.cancelRequest(clubId) } }
            } else {
                bigButton(club.joinPolicy == .open ? featureText("Beitreten", "Join") : featureText("Beitritt anfragen", "Request to join"), filled: true) { Task { await model.join(clubId) } }
            }
        }
    }

    private func bigButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if model.busy { ProgressView().tint(filled ? AppColor.onBrand : AppColor.accent) } else { Text(title) } }
                .font(.headline).foregroundColor(filled ? AppColor.onBrand : AppColor.accent)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(filled ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(AppColor.accentSoft), in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
        .disabled(model.busy || model.pendingMembership)
    }
}
