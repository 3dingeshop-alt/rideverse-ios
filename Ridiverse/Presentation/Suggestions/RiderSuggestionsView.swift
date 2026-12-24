import SwiftUI

/// Blatt „Fahrer wie du“: bis zu 5 aktive Fahrer mit ähnlicher Fahrzeugart zum Folgen.
struct RiderSuggestionsView: View {
    @ObservedObject var model: RiderSuggestionsViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: RVSpacing.m) {
                    Text(featureText("Diese Fahrer sind gerade aktiv und fahren Ähnliches wie du.", "These riders are active right now and ride something like you do."))
                        .font(.subheadline).foregroundColor(AppColor.textSecondary)
                        .padding(.horizontal, RVSpacing.l)
                    RVGroup {
                        ForEach(model.riders) { rider in
                            row(rider)
                            if rider.id != model.riders.last?.id { RVDivider(inset: 68) }
                        }
                    }
                    if let message = model.message {
                        Text(message).font(.footnote).foregroundColor(AppColor.error).padding(.horizontal, RVSpacing.l)
                    }
                }
                .padding(.vertical, RVSpacing.l)
            }
            .background(AppColor.background.ignoresSafeArea())
            .navigationTitle(featureText("Fahrer wie du", "Riders like you"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(featureText("Fertig", "Done")) { model.presented = false }
                }
            }
        }
    }

    private func subtitle(_ rider: RiderSuggestion) -> String {
        guard let category = rider.vehicleCategory else { return "@" + rider.username }
        return "@" + rider.username + " · " + category.localizedLabel
    }

    private func row(_ rider: RiderSuggestion) -> some View {
        let done = model.followed.contains(rider.uid)
        return HStack(spacing: RVSpacing.m) {
            AuthorAvatar(avatarUrl: rider.avatarUrl, username: rider.username, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(rider.displayName.isEmpty ? rider.username : rider.displayName)
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary).lineLimit(1)
                Text(subtitle(rider))
                    .font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(1)
            }
            Spacer(minLength: RVSpacing.s)
            Button(done ? featureText("Du folgst", "Following") : featureText("Folgen", "Follow")) {
                Task { await model.follow(rider) }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(AppColor.accent)
            .disabled(done || model.pending.contains(rider.uid))
        }
        .padding(.horizontal, RVSpacing.l)
        .padding(.vertical, RVSpacing.m)
    }
}

private struct RiderSuggestionsSheet: ViewModifier {
    let user: User?
    let allowed: Bool
    @StateObject private var model = RiderSuggestionsViewModel()

    func body(content: Content) -> some View {
        content
            .task(id: allowed ? user?.uid : nil) {
                if allowed, let user { await model.loadIfNeeded(user: user) }
            }
            .sheet(isPresented: $model.presented, onDismiss: { model.closed() }) { RiderSuggestionsView(model: model) }
    }
}

extension View {
    /// `allowed`: erst wenn keine Einführung, kein Hinweis, kein Alarm und keine Fahrt im Weg ist.
    func riderSuggestions(user: User?, allowed: Bool) -> some View {
        modifier(RiderSuggestionsSheet(user: user, allowed: allowed))
    }
}
