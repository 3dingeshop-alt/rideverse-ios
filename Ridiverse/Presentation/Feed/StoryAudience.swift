import SwiftUI

/// Aufrufe und Likes der gerade gezeigten Story. Zahlen und Namen kommen immer vom Server.
@MainActor final class StoryAudienceModel: ObservableObject {
    struct Person: Identifiable {
        let id: String
        let name: String
        let avatar: String?
        let liked: Bool
    }

    /// `nil`, solange der Server noch nicht geantwortet hat.
    @Published private(set) var likeCount: Int?
    @Published private(set) var viewCount: Int?
    @Published private(set) var liked = false
    @Published private(set) var people: [Person]?
    @Published private(set) var failed = false
    private var storyId = ""
    private var sending = false
    private let repository = StoryRepository()

    /// Meldet den Aufruf und holt die Zahlen.
    func open(_ id: String) async {
        storyId = id
        likeCount = nil; viewCount = nil; liked = false; people = nil; failed = false
        guard let row = try? await repository.view(id), storyId == id else { return }
        apply(row)
    }

    /// Wirkt sofort und springt zurück, wenn der Server ablehnt. `false` heißt fehlgeschlagen.
    func toggleLike() async -> Bool {
        guard !sending, let count = likeCount else { return true }
        let id = storyId, before = liked
        sending = true
        defer { sending = false }
        liked = !before
        likeCount = max(0, count + (before ? -1 : 1))
        do {
            let row = try await repository.setLike(id, liked: !before)
            if storyId == id { apply(row) }
            return true
        } catch {
            if storyId == id { liked = before; likeCount = count }
            return false
        }
    }

    func loadPeople() async {
        let id = storyId
        failed = false
        do {
            let row = try await repository.audience(id)
            guard storyId == id else { return }
            apply(row)
            people = (row["people"] as? [[String: Any]] ?? []).compactMap { person in
                guard let uid = person["uid"] as? String else { return nil }
                return Person(id: uid, name: person["name"] as? String ?? "RideVerse", avatar: person["avatarUrl"] as? String, liked: person["liked"] as? Bool ?? false)
            }
        } catch { if storyId == id { failed = true } }
    }

    private func apply(_ row: [String: Any]) {
        likeCount = (row["likeCount"] as? NSNumber)?.intValue ?? likeCount
        viewCount = (row["viewCount"] as? NSNumber)?.intValue ?? viewCount
        liked = row["liked"] as? Bool ?? liked
    }
}

/// „Wer hat geschaut“: nur für die eigene Story.
struct StoryAudienceSheet: View {
    @ObservedObject var model: StoryAudienceModel

    var body: some View {
        NavigationStack {
            Group {
                if let people = model.people {
                    if people.isEmpty {
                        note("eye", featureText("Noch keine Aufrufe", "No views yet"))
                    } else {
                        List(people) { person in
                            HStack(spacing: RVSpacing.m) {
                                AuthorAvatar(avatarUrl: person.avatar, username: person.name, size: 38, uid: person.id)
                                Text(person.name).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                                Spacer()
                                if person.liked {
                                    Image(systemName: "heart.fill").foregroundColor(AppColor.signal).accessibilityLabel(featureText("Gefällt", "Liked"))
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }
                } else if model.failed {
                    VStack(spacing: RVSpacing.m) {
                        note("wifi.slash", featureText("Konnte nicht geladen werden", "Could not load"))
                        Button(featureText("Erneut versuchen", "Try again")) { Task { await model.loadPeople() } }.foregroundColor(AppColor.accent)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .task { await model.loadPeople() }
    }

    private var title: String {
        let views = model.viewCount ?? 0, likes = model.likeCount ?? 0
        return featureText("\(views) Aufrufe · \(likes) Likes", "\(views) views · \(likes) likes")
    }

    private func note(_ icon: String, _ text: String) -> some View {
        VStack(spacing: RVSpacing.s) {
            Image(systemName: icon).font(.title2)
            Text(text).font(.subheadline)
        }
        .foregroundColor(AppColor.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(RVSpacing.xl)
    }
}
