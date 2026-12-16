import SwiftUI

/// Stufe, Gründe und „Freischaltung beantragen“ – im Menü und auf dem Sperrbildschirm.
struct AccountStatusCard: View {
    @State private var status: AccountStatus?
    @State private var message = ""
    @State private var busy = false
    @State private var error: String?
    private let repo = AccountStatusRepository()

    var body: some View {
        VStack(alignment: .leading, spacing: RVSpacing.m) {
            if let status {
                HStack(spacing: RVSpacing.m) {
                    Image(systemName: status.level == "GOOD" ? "checkmark.seal.fill" : status.level == "BLOCKED" ? "hand.raised.fill" : "exclamationmark.triangle.fill")
                        .font(.title).foregroundColor(status.level == "GOOD" ? AppColor.accent : AppColor.error)
                    Text(featureText("Kontostatus: ", "Account status: ") + status.title).font(.title3.weight(.heavy)).foregroundColor(AppColor.textPrimary)
                }
                if !status.banReason.isEmpty { Text(status.banReason).font(.subheadline).foregroundColor(AppColor.textPrimary) }
                ForEach(status.entries) { entry in EntryRow(entry: entry) }
                if status.level != "GOOD" { request(status) }
            } else if error == nil {
                ProgressView().tint(AppColor.accent)
            }
            if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await load() }
    }

    @ViewBuilder private func request(_ status: AccountStatus) -> some View {
        if status.requestStatus == "OPEN" {
            Text(featureText("Dein Antrag wird geprüft.", "Your request is being reviewed."))
                .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textSecondary)
        } else {
            if status.requestStatus == "REJECTED" {
                Text(featureText("Dein letzter Antrag wurde abgelehnt.", "Your last request was rejected.")).font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            TextField(featureText("Deine Erklärung (freiwillig)", "Your explanation (optional)"), text: $message, axis: .vertical)
                .lineLimit(2...6).padding(RVSpacing.m)
                .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            Button { Task { await send() } } label: {
                Text(featureText("Freischaltung beantragen", "Request unblocking")).font(.headline).foregroundColor(AppColor.onBrand)
                    .frame(maxWidth: .infinity).padding(.vertical, 14).background(AppColor.pulse, in: Capsule())
            }
            .disabled(busy)
        }
    }

    private func load() async {
        do { status = try await repo.status(); error = nil } catch { self.error = error.clubMessage }
    }

    private func send() async {
        busy = true; defer { busy = false }
        do { try await repo.requestUnblock(message); await load() } catch { self.error = error.clubMessage }
    }
}

private struct EntryRow: View {
    let entry: AccountStatus.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.reason).font(.footnote).foregroundColor(AppColor.textPrimary)
            Text(entry.date.formatted(date: .abbreviated, time: .omitted) + " · " + featureText("Punkte: ", "Points: ") + "\(entry.points)")
                .font(.caption).foregroundColor(AppColor.textSecondary)
        }
    }
}

struct AccountStatusView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                AccountStatusCard()
                Text(featureText("Beiträge und gemeldete Kommentare werden auch automatisch durch eine KI geprüft. Verstöße geben Punkte, die nach 90 Tagen verfallen. Die KI kann sich irren – du kannst eine Prüfung durch einen Menschen beantragen.",
                                 "Posts and reported comments are also checked automatically by AI. Violations add points that expire after 90 days. AI can be wrong – you can ask for a human review."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Kontostatus", "Account status"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Verwaltung: offene Freischaltanträge. Entscheiden darf nur der Admin.
struct UnblockRequestsView: View {
    @State private var requests: [UnblockRequest] = []
    @State private var loading = true
    @State private var error: String?
    private let repo = AccountStatusRepository()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.m) {
                if let error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if loading { ProgressView().tint(AppColor.accent).frame(maxWidth: .infinity) }
                else if requests.isEmpty { Text(featureText("Keine offenen Anträge.", "No open requests.")).font(.subheadline).foregroundColor(AppColor.textSecondary) }
                ForEach(requests) { request in card(request) }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Freischaltanträge", "Unblock requests"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func card(_ request: UnblockRequest) -> some View {
        VStack(alignment: .leading, spacing: RVSpacing.s) {
            NavigationLink { UserProfileView(uid: request.uid) } label: {
                Text("@" + request.username).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
            }
            if !request.message.isEmpty { Text(request.message).font(.subheadline).foregroundColor(AppColor.textPrimary) }
            if !request.banReason.isEmpty { Text(request.banReason).font(.footnote).foregroundColor(AppColor.error) }
            ForEach(request.entries) { entry in EntryRow(entry: entry) }
            HStack(spacing: RVSpacing.l) {
                Button(featureText("Freischalten", "Unblock")) { Task { await decide(request, true) } }
                    .font(.subheadline.weight(.bold)).foregroundColor(AppColor.accent)
                Button(featureText("Ablehnen", "Reject")) { Task { await decide(request, false) } }
                    .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.error)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RVSpacing.m)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: RVRadius.l, style: .continuous))
    }

    private func load() async {
        do { requests = try await repo.openRequests(); error = nil } catch { self.error = error.clubMessage }
        loading = false
    }

    private func decide(_ request: UnblockRequest, _ approve: Bool) async {
        do {
            try await repo.decide(uid: request.uid, approve: approve)
            requests.removeAll { $0.id == request.id }
        } catch { self.error = error.clubMessage }
    }
}
