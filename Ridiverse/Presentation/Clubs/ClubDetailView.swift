import SwiftUI
import PhotosUI

/// Clubseite: Titelbild, Logo und Zahlen, Beitreten, darunter die Reiter Beiträge, Garage, Galerie und Mitglieder.
@MainActor final class ClubDetailModel: ObservableObject {
    @Published var club: Club?
    @Published var members: [ClubMember] = []
    @Published var requests: [ClubMember] = []
    @Published var posts: [ClubPost] = []
    @Published var vehicles: [ClubVehicle] = []
    @Published var role: String?
    @Published var requested = false
    @Published var loading = true
    @Published var busy = false
    @Published var checkingImage = false
    @Published var error: String?
    @Published var notice: String?
    @Published var gone = false
    /// Beitreten, Verlassen oder Zurückziehen läuft noch (die Oberfläche zeigt das Ergebnis schon).
    @Published var pendingMembership = false
    /// Vorläufige Änderung der Mitgliederzahl, bis der Server den neuen Stand liefert.
    @Published var memberDelta = 0
    private let repo = ClubRepository()
    var isOwner: Bool { role == "OWNER" }
    /// Erst nach der Serverbestätigung: vorher gäbe es für Chat und Beiträge noch keine Rechte.
    var isMember: Bool { role != nil && !pendingMembership }
    var myUid: String? { repo.myUid }

    func load(_ id: String) async {
        do {
            guard let club = try await repo.club(id) else { gone = true; loading = false; return }
            self.club = club
            let blocked = (try? await SocialRepository().getBlockedUids()) ?? []
            members = try await repo.members(of: id)
            posts = ((try? await repo.posts(of: id)) ?? []).filter { !blocked.contains($0.authorUid) }
            vehicles = ((try? await repo.vehicles(of: id)) ?? []).filter { !blocked.contains($0.ownerUid) }
            let state = try await repo.mine()
            role = state.roles[id]; requested = state.requested.contains(id)
            if role == "OWNER" { requests = (try? await repo.requests(for: id, ownerUid: club.ownerUid)) ?? [] } else { requests = [] }
        } catch { self.error = error.clubMessage }
        loading = false
    }

    private func run(_ id: String, _ action: () async throws -> Void) async {
        busy = true; error = nil
        defer { busy = false }
        do { try await action(); await load(id) } catch { self.error = error.clubMessage }
    }

    func join(_ id: String) async {
        let open = club?.joinPolicy == .open
        await membership(id, apply: {
            if open { self.role = "MEMBER"; self.memberDelta = 1 } else { self.requested = true }
        }) { _ = try await self.repo.join(id) }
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
            await load(id)
        } catch {
            role = before.role; requested = before.requested
            self.error = error.clubMessage
        }
        memberDelta = 0
        pendingMembership = false
    }
    func decide(_ id: String, _ uid: String, accept: Bool) async { await run(id) { try await self.repo.decide(id, uid: uid, accept: accept) } }
    func remove(_ id: String, _ uid: String) async { await run(id) { try await self.repo.remove(id, uid: uid) } }
    func deletePost(_ id: String, _ postId: String) async { await run(id) { try await self.repo.deletePost(postId) } }
    func deleteVehicle(_ id: String, _ vehicleId: String) async { await run(id) { try await self.repo.removeVehicle(vehicleId) } }
    func delete(_ id: String) async {
        busy = true
        do { try await repo.delete(id); gone = true } catch { self.error = error.clubMessage }
        busy = false
    }

    func report(_ type: String, _ itemId: String) async {
        do { try await repo.report(type: type, id: itemId); notice = featureText("Danke, wir prüfen das.", "Thanks, we will check it.") }
        catch { self.error = error.clubMessage }
    }

    func setImage(_ id: String, _ item: PhotosPickerItem, cover: Bool) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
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
                    Text(model.error ?? featureText("Dieser Club ist nicht mehr verfügbar.", "This club is no longer available."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary).padding(RVSpacing.l)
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
        .onChange(of: model.gone) { gone in if gone { dismiss() } }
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
            if model.isMember { ClubSocialLinks(clubId: clubId, name: club.name, myUid: model.myUid, isOwner: model.isOwner) }
            if model.checkingImage { ClubImageCheckStatus() }
            if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
            if let notice = model.notice { Text(notice).font(.footnote).foregroundColor(AppColor.accent) }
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

    @ViewBuilder private func actionButton(_ club: Club) -> some View {
        if model.role == nil {
            if model.requested {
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
        .disabled(model.busy)
    }
}
