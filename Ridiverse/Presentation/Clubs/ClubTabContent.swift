import SwiftUI

/// Inhalt der Reiter auf der Clubseite.
struct ClubTabContent: View {
    let tab: ClubTab
    let clubId: String
    @ObservedObject var model: ClubDetailModel
    @State private var composing = false
    @State private var addingVehicle = false
    @State private var memberQuery = ""
    @State private var removing: ClubMember?
    private let columns = [GridItem(.flexible(), spacing: RVSpacing.m), GridItem(.flexible(), spacing: RVSpacing.m)]

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            switch tab {
            case .posts: posts
            case .garage: garage
            case .gallery: gallery
            case .members: members
            }
        }
        .sheet(isPresented: $composing, onDismiss: { Task { await model.load(clubId) } }) { NavigationStack { ClubPostComposer(clubId: clubId) } }
        .sheet(isPresented: $addingVehicle, onDismiss: { Task { await model.load(clubId) } }) { NavigationStack { ClubVehicleForm(clubId: clubId) } }
        .confirmationDialog(featureText("Mitglied entfernen?", "Remove member?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { person in
            Button(featureText("Entfernen", "Remove"), role: .destructive) { Task { await model.remove(clubId, person.uid) } }
        } message: { person in Text(person.title) }
    }

    // MARK: Beiträge

    @ViewBuilder private var posts: some View {
        if model.isMember { addButton(featureText("Beitrag schreiben", "Write a post"), icon: "square.and.pencil") { composing = true } }
        if model.postsFailed { loadFailed(featureText("Die Beiträge konnten nicht geladen werden.", "The posts could not be loaded.")) }
        else if model.posts.isEmpty {
            empty(model.isMember ? featureText("Noch keine Beiträge. Zeig den anderen dein letztes Projekt oder eure letzte Tour.", "No posts yet. Show the others your latest project or your last tour.")
                                 : featureText("Noch keine Beiträge.", "No posts yet."))
        }
        ForEach(model.posts) { post in postCard(post) }
    }

    private func postCard(_ post: ClubPost) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            HStack(spacing: RVSpacing.s) {
                NavigationLink { UserProfileView(uid: post.authorUid) } label: {
                    HStack(spacing: RVSpacing.s) {
                        AuthorAvatar(avatarUrl: post.authorAvatarUrl, username: post.authorUsername, size: 32)
                        Text(post.authorName).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text(Date(timeIntervalSince1970: Double(post.createdAt) / 1000).formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundColor(AppColor.textSecondary)
                itemMenu(owner: post.authorUid,
                         report: { Task { await model.report("clubPost", post.id) } },
                         delete: { Task { await model.deletePost(clubId, post.id) } })
            }
            if !post.text.isEmpty { Text(post.text).font(.body).foregroundColor(AppColor.textPrimary) }
            if post.imageUrl != nil {
                ClubImage(url: post.imageUrl) { AppColor.surfaceElevated }
                    .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
        }
        .padding(RVSpacing.m)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    // MARK: Garage

    @ViewBuilder private var garage: some View {
        if model.isMember { addButton(featureText("Mein Fahrzeug zeigen", "Show my vehicle"), icon: "plus") { addingVehicle = true } }
        if model.vehiclesFailed { loadFailed(featureText("Die Fahrzeuge konnten nicht geladen werden.", "The vehicles could not be loaded.")) }
        else if model.vehicles.isEmpty {
            empty(featureText("Noch keine Fahrzeuge. Deine private Garage bleibt privat – hier erscheint nur, was du selbst einstellst.",
                              "No vehicles yet. Your private garage stays private – only what you add here is shown."))
        }
        LazyVGrid(columns: columns, spacing: RVSpacing.m) {
            ForEach(model.vehicles) { vehicle in vehicleCard(vehicle) }
        }
    }

    private func vehicleCard(_ vehicle: ClubVehicle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ClubImage(url: vehicle.imageUrl) {
                ZStack {
                    AppColor.surfaceElevated
                    RVClubMark().foregroundColor(AppColor.textSecondary.opacity(0.35)).padding(RVSpacing.xxl)
                }
            }
            .frame(height: 150)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vehicle.name).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                    Text([vehicle.year.map { String($0) }, vehicle.ownerName].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                itemMenu(owner: vehicle.ownerUid,
                         report: { Task { await model.report("clubVehicle", vehicle.id) } },
                         delete: { Task { await model.deleteVehicle(clubId, vehicle.id) } })
            }
            .padding(RVSpacing.s)
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
    }

    // MARK: Galerie

    @ViewBuilder private var gallery: some View {
        let pictures = model.posts.filter { $0.imageUrl != nil }
        if model.postsFailed { loadFailed(featureText("Die Bilder konnten nicht geladen werden.", "The pictures could not be loaded.")) }
        else if pictures.isEmpty { empty(featureText("Noch keine Bilder. Bilder aus den Beiträgen erscheinen hier.", "No pictures yet. Pictures from posts show up here.")) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
            ForEach(pictures) { post in
                NavigationLink {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        CachedAsyncImage(url: URL(string: post.imageUrl ?? "")) { phase in
                            if let image = phase.image { image.resizable().scaledToFit() } else { ProgressView() }
                        }
                    }
                } label: {
                    ClubImage(url: post.imageUrl) { AppColor.surfaceElevated }.aspectRatio(1, contentMode: .fit)
                }
            }
        }
    }

    // MARK: Mitglieder

    private var shownMembers: [ClubMember] {
        let needle = memberQuery.trimmingCharacters(in: CharacterSet(charactersIn: "@ ")).lowercased()
        return model.members.filter { needle.isEmpty || $0.title.lowercased().contains(needle) || $0.username.lowercased().contains(needle) }
    }

    @ViewBuilder private var members: some View {
        if model.isOwner && model.requestsFailed { loadFailed(featureText("Offene Anfragen konnten nicht geladen werden.", "Open requests could not be loaded.")) }
        if model.isOwner && !model.requests.isEmpty {
            Text(featureText("ANFRAGEN", "REQUESTS")).font(.footnote.weight(.heavy)).tracking(1.2).foregroundColor(AppColor.textSecondary)
            ForEach(model.requests) { person in requestRow(person) }
        }
        RVSearchField(placeholder: featureText("Name oder @Nutzername", "Name or @username"), text: $memberQuery)
        if shownMembers.isEmpty && !memberQuery.isEmpty { empty(featureText("Niemand gefunden.", "Nobody found.")) }
        ForEach(shownMembers) { person in memberRow(person) }
    }

    private func requestRow(_ person: ClubMember) -> some View {
        HStack(spacing: RVSpacing.m) {
            NavigationLink { UserProfileView(uid: person.uid) } label: {
                HStack(spacing: RVSpacing.m) {
                    AuthorAvatar(avatarUrl: person.avatarUrl, username: person.username, size: 40)
                    Text(person.title).font(.subheadline).foregroundColor(AppColor.textPrimary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button(featureText("Ablehnen", "Decline")) { Task { await model.decide(clubId, person, accept: false) } }
                .font(.footnote.weight(.semibold)).foregroundColor(AppColor.textSecondary)
            Button(featureText("Annehmen", "Accept")) { Task { await model.decide(clubId, person, accept: true) } }
                .font(.footnote.weight(.bold)).foregroundColor(AppColor.accent)
        }
        .disabled(model.busy)
    }

    private func memberRow(_ person: ClubMember) -> some View {
        HStack(spacing: RVSpacing.m) {
            NavigationLink { UserProfileView(uid: person.uid) } label: {
                HStack(spacing: RVSpacing.m) {
                    AuthorAvatar(avatarUrl: person.avatarUrl, username: person.username, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.title).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                        Text("@" + person.username).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if person.isOwner {
                Label(featureText("Gründer", "Founder"), systemImage: "trophy.fill").font(.caption.weight(.bold)).foregroundColor(AppColor.accent)
            } else if model.isOwner {
                Button(featureText("Entfernen", "Remove")) { removing = person }
                    .font(.footnote.weight(.semibold)).foregroundColor(AppColor.error).disabled(model.busy)
            } else {
                Text(featureText("Mitglied", "Member")).font(.caption).foregroundColor(AppColor.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Bausteine

    private func loadFailed(_ text: String) -> some View {
        HStack(spacing: RVSpacing.s) {
            Label(text, systemImage: "wifi.exclamationmark").font(.subheadline).foregroundColor(AppColor.warning)
            Spacer(minLength: 0)
            Button(featureText("Erneut", "Retry")) { Task { await model.load(clubId) } }.font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
        }
        .padding(.vertical, RVSpacing.m)
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundColor(AppColor.textSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, RVSpacing.m)
    }

    private func addButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
        }
    }

    /// Eigenes löschen (auch der Gründer), Fremdes melden.
    private func itemMenu(owner: String, report: @escaping () -> Void, delete: @escaping () -> Void) -> some View {
        Menu {
            if owner == model.myUid || model.isOwner {
                Button(role: .destructive, action: delete) { Label(featureText("Löschen", "Delete"), systemImage: "trash") }
            }
            if owner != model.myUid {
                Button(action: report) { Label(featureText("Melden", "Report"), systemImage: "flag") }
            }
        } label: {
            Image(systemName: "ellipsis").foregroundColor(AppColor.textSecondary).frame(width: 28, height: 28).contentShape(Rectangle())
        }
    }
}
