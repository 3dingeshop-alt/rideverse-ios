import SwiftUI

/// Zeile oben im Postfach; die Zahl zeigt Ungelesenes.
struct ActivityInboxRow: View {
    @State private var unread = 0

    var body: some View {
        RVGroup {
            NavigationLink { ActivityListView() } label: {
                RVListRow(icon: "at", title: featureText("Aktivitäten", "Activity"),
                          subtitle: featureText("Erwähnungen", "Mentions"),
                          badge: unread > 0 ? "\(unread)" : nil)
            }.buttonStyle(.plain)
        }
        .task { if let result = try? await ActivityRepository().load(markRead: false) { unread = result.unread } }
    }
}

struct ActivityListView: View {
    @State private var items: [ActivityItem] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            if loading {
                ProgressView().tint(AppColor.accent)
            } else if failed {
                ErrorStateView(message: featureText("Aktivitäten konnten nicht geladen werden.", "Could not load activity."))
            } else if items.isEmpty {
                EmptyStateView(message: featureText("Noch keine Erwähnungen.", "No mentions yet."), systemImage: "at")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            NavigationLink { ContentDestinationView(item: item.content) } label: { row(item) }
                                .buttonStyle(.plain)
                            RVDivider()
                        }
                    }
                }
            }
        }
        .navigationTitle(featureText("Aktivitäten", "Activity"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do { items = try await ActivityRepository().load(markRead: true).items; failed = false }
            catch { failed = items.isEmpty }
            loading = false
        }
    }

    private func row(_ item: ActivityItem) -> some View {
        HStack(alignment: .top, spacing: RVSpacing.m) {
            AuthorAvatar(avatarUrl: item.actorAvatarUrl, username: item.actorName, size: 40, uid: item.actorUid)
            VStack(alignment: .leading, spacing: RVSpacing.xs) {
                Text("@" + item.actorName + " " + featureText("hat dich erwähnt", "mentioned you"))
                    .font(.subheadline.weight(item.read ? .regular : .semibold)).foregroundColor(AppColor.textPrimary)
                Text(item.text).font(.footnote).foregroundColor(AppColor.textSecondary).lineLimit(2)
                Text(item.created.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: item.isVideo ? "play.rectangle" : "photo").foregroundColor(AppColor.textSecondary)
        }
        .padding(.horizontal, RVSpacing.l).padding(.vertical, RVSpacing.m)
        .contentShape(Rectangle())
    }
}
