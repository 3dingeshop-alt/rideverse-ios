import SwiftUI

/// Clubseite: Kopf mit Logo und Zahlen, Beitreten/Anfragen/Verlassen, Mitglieder, für den Gründer Anfragen und Löschen.
@MainActor final class ClubDetailModel: ObservableObject {
    @Published var club: Club?
    @Published var members: [ClubMember] = []
    @Published var requests: [ClubMember] = []
    @Published var role: String?
    @Published var requested = false
    @Published var loading = true
    @Published var busy = false
    @Published var error: String?
    @Published var gone = false
    private let repo = ClubRepository()
    var isOwner: Bool { role == "OWNER" }

    func load(_ id: String) async {
        do {
            guard let club = try await repo.club(id) else { gone = true; loading = false; return }
            self.club = club
            async let loadedMembers = repo.members(of: id)
            async let loadedMine = repo.mine()
            members = try await loadedMembers
            let state = try await loadedMine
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

    func join(_ id: String) async { await run(id) { _ = try await self.repo.join(id) } }
    func cancelRequest(_ id: String) async { await run(id) { try await self.repo.cancelRequest(id) } }
    func leave(_ id: String) async { await run(id) { try await self.repo.leave(id) } }
    func decide(_ id: String, _ uid: String, accept: Bool) async { await run(id) { try await self.repo.decide(id, uid: uid, accept: accept) } }
    func remove(_ id: String, _ uid: String) async { await run(id) { try await self.repo.remove(id, uid: uid) } }
    func delete(_ id: String) async { busy = true; do { try await repo.delete(id); gone = true } catch { self.error = error.clubMessage }; busy = false }
}

struct ClubDetailView: View {
    let clubId: String
    @StateObject private var model = ClubDetailModel()
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLeave = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                if let club = model.club {
                    header(club)
                    if !club.description.isEmpty { Text(club.description).font(.body).foregroundColor(AppColor.textPrimary) }
                    actionButton(club)
                    if let error = model.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                    if model.isOwner && !model.requests.isEmpty { requestsSection(club) }
                    membersSection(club)
                    if model.isOwner { ownerSection }
                } else if model.loading {
                    ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity).padding(.top, RVSpacing.xxxl)
                } else {
                    Text(model.error ?? featureText("Dieser Club ist nicht mehr verfügbar.", "This club is no longer available."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary)
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(model.club?.name ?? "Club")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(clubId) }
        .refreshable { await model.load(clubId) }
        .onChange(of: model.gone) { if $0 { dismiss() } }
        .confirmationDialog(featureText("Club verlassen?", "Leave club?"), isPresented: $confirmLeave, titleVisibility: .visible) {
            Button(featureText("Verlassen", "Leave"), role: .destructive) { Task { await model.leave(clubId) } }
        }
        .confirmationDialog(featureText("Club löschen? Das kann nicht rückgängig gemacht werden.", "Delete club? This cannot be undone."), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(featureText("Löschen", "Delete"), role: .destructive) { Task { await model.delete(clubId) } }
        }
    }

    private func header(_ club: Club) -> some View {
        HStack(spacing: RVSpacing.l) {
            ClubLogo(club: club, size: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(club.name).font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                Text([club.city, club.joinPolicy == .open ? featureText("Offen", "Open") : featureText("Auf Anfrage", "By request")].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                Text(featureText("\(club.memberCount) Mitglieder", "\(club.memberCount) members")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func actionButton(_ club: Club) -> some View {
        if model.role == nil {
            if model.requested {
                bigButton(featureText("Anfrage zurückziehen", "Withdraw request"), filled: false) { Task { await model.cancelRequest(clubId) } }
            } else {
                bigButton(club.joinPolicy == .open ? featureText("Beitreten", "Join") : featureText("Beitritt anfragen", "Request to join"), filled: true) { Task { await model.join(clubId) } }
            }
        } else if !model.isOwner {
            bigButton(featureText("Club verlassen", "Leave club"), filled: false) { confirmLeave = true }
        }
    }

    private func bigButton(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group { if model.busy { ProgressView().tint(filled ? AppColor.onBrand : AppColor.accent) } else { Text(title) } }
                .font(.headline).foregroundColor(filled ? AppColor.onBrand : AppColor.accent)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(filled ? AnyShapeStyle(AppColor.pulse) : AnyShapeStyle(AppColor.accentSoft), in: Capsule())
        }
        .disabled(model.busy)
    }

    private func requestsSection(_ club: Club) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("ANFRAGEN", "REQUESTS")).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
            RVGroup {
                ForEach(Array(model.requests.enumerated()), id: \.element.id) { index, person in
                    if index > 0 { RVDivider() }
                    HStack(spacing: RVSpacing.m) {
                        Text(person.title).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        Spacer(minLength: 0)
                        Button(featureText("Ablehnen", "Decline")) { Task { await model.decide(clubId, person.uid, accept: false) } }
                            .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
                        Button(featureText("Annehmen", "Accept")) { Task { await model.decide(clubId, person.uid, accept: true) } }
                            .font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
                    }
                    .padding(RVSpacing.l)
                }
            }
        }
    }

    private func membersSection(_ club: Club) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(featureText("MITGLIEDER", "MEMBERS")).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
            RVGroup {
                ForEach(Array(model.members.enumerated()), id: \.element.id) { index, person in
                    if index > 0 { RVDivider() }
                    HStack(spacing: RVSpacing.m) {
                        NavigationLink { UserProfileView(uid: person.uid) } label: {
                            Text(person.title).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        }
                        if person.isOwner { Text(featureText("Gründer", "Founder")).font(.caption.weight(.bold)).foregroundColor(AppColor.accent) }
                        Spacer(minLength: 0)
                        if model.isOwner && !person.isOwner {
                            Button(featureText("Entfernen", "Remove")) { Task { await model.remove(clubId, person.uid) } }
                                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.error)
                        }
                    }
                    .padding(RVSpacing.l)
                }
            }
        }
    }

    private var ownerSection: some View {
        Button(role: .destructive) { confirmDelete = true } label: {
            Text(featureText("Club löschen", "Delete club")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
    }
}
