import SwiftUI

@MainActor
final class FriendsManageModel: ObservableObject {
    @Published var overview = FriendOverview()
    @Published var busy = false
    @Published var message: String?
    private let repository = FriendRepository.shared

    func load() async {
        do { overview = try await repository.overview() } catch { message = error.localizedDescription }
    }

    func act(_ action: @escaping (FriendRepository) async throws -> FriendState) async {
        busy = true; message = nil
        do { _ = try await action(repository); overview = try await repository.overview() } catch { message = error.localizedDescription }
        busy = false
    }
}

/// Freunde verwalten: offene Anfragen annehmen/ablehnen, eigene Anfragen zurückziehen, Freunde entfernen.
/// Standorte auf der Freunde-Karte sehen nur hier bestätigte Personen (Server `friendships.js`). Spiegel zu Android `FriendsManageSection`.
struct FriendsManageView: View {
    @StateObject private var model = FriendsManageModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(featureText("Freunde", "Friends")).font(.headline)
            Text(featureText("Eine Freundschaft gilt erst, wenn beide zugestimmt haben. Anfragen sendest du auf dem Profil der Person.", "A friendship only counts once both people agreed. Send requests from the person's profile."))
                .font(.footnote).foregroundColor(AppColor.textSecondary)
            if !model.overview.incoming.isEmpty {
                section(featureText("Offene Anfragen", "Open requests"), model.overview.incoming) { person in
                    Button(featureText("Annehmen", "Accept")) { Task { await model.act { try await $0.respond(uid: person.uid, accept: true) } } }.foregroundColor(AppColor.accent)
                    Button(featureText("Ablehnen", "Decline")) { Task { await model.act { try await $0.respond(uid: person.uid, accept: false) } } }.foregroundColor(AppColor.textSecondary)
                }
            }
            if !model.overview.friends.isEmpty {
                section(featureText("Bestätigte Freunde", "Confirmed friends"), model.overview.friends) { person in
                    Button(featureText("Entfernen", "Remove")) { Task { await model.act { try await $0.remove(uid: person.uid) } } }.foregroundColor(AppColor.textSecondary)
                }
            }
            if !model.overview.outgoing.isEmpty {
                section(featureText("Von dir angefragt", "Requested by you"), model.overview.outgoing) { person in
                    Button(featureText("Zurückziehen", "Withdraw")) { Task { await model.act { try await $0.remove(uid: person.uid) } } }.foregroundColor(AppColor.textSecondary)
                }
            }
            if model.overview.incoming.isEmpty && model.overview.friends.isEmpty && model.overview.outgoing.isEmpty {
                Text(featureText("Noch keine Freunde oder Anfragen.", "No friends or requests yet.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            if let message = model.message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RVSpacing.l)
        .rvGlass(cornerRadius: RVRadius.l)
        .disabled(model.busy)
        .task { await model.load() }
    }

    private func section<Actions: View>(_ title: String, _ people: [FriendPerson], @ViewBuilder actions: @escaping (FriendPerson) -> Actions) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            ForEach(people) { person in
                HStack(spacing: 10) {
                    AuthorAvatar(avatarUrl: person.avatarUrl, username: person.username, size: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(person.displayName.isEmpty ? person.username : person.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("@" + person.username).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    actions(person).font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}
