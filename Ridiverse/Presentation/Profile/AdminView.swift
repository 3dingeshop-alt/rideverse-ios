import SwiftUI
import FirebaseFunctions

struct AdminContentReport: Identifiable {
    let id: String
    let type: String
    let reporter: String
    let reason: String
    let excerpt: String
}

@MainActor
final class AdminViewModel: ObservableObject {
    @Published var users: [User] = []
    @Published var isLoading = false
    @Published var toast: String?
    @Published var reports: [AdminContentReport] = []

    private let repo = AdminRepository()
    private let functions = Functions.functions(region: "europe-west3")

    func loadReports() async {
        do {
            let result = try await functions.httpsCallable("getOpenContentReports").call()
            let data = result.data as? [String: Any]
            reports = (data?["reports"] as? [[String: Any]] ?? []).compactMap { row in
                guard let id = row["id"] as? String else { return nil }
                return AdminContentReport(id: id, type: row["targetType"] as? String ?? "Inhalt",
                    reporter: row["reporterUsername"] as? String ?? "Nutzer",
                    reason: row["reason"] as? String ?? "–", excerpt: row["excerpt"] as? String ?? "")
            }
        } catch { toast = "Meldungen konnten nicht geladen werden: \(error.localizedDescription)" }
    }

    func resolve(_ report: AdminContentReport, action: String) async {
        do {
            _ = try await functions.httpsCallable("resolveContentReport").call(["reportId": report.id, "action": action])
            reports.removeAll { $0.id == report.id }
            toast = "Meldung bearbeitet."
        } catch { toast = "Bearbeitung fehlgeschlagen: \(error.localizedDescription)" }
    }

    func search(_ text: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            users = try await repo.searchUsers(usernamePrefix: text.trimmingCharacters(in: .whitespaces))
        } catch {
            toast = "Suche fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func toggleVerified(_ user: User) async {
        let newValue = !user.isVerified
        do {
            try await repo.setVerified(uid: user.uid, verified: newValue)
            update(user.uid) { $0.isVerified = newValue }
            toast = newValue ? "Häkchen vergeben." : "Häkchen entzogen."
        } catch {
            toast = "Fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    /// Admin: Moderator-Rolle vergeben/entziehen (Cloud Function setModerator).
    func toggleModerator(_ user: User) async {
        let newValue = !user.isModerator
        do {
            _ = try await functions.httpsCallable("setModerator").call(["uid": user.uid, "enabled": newValue])
            update(user.uid) { $0.isModerator = newValue }
            toast = newValue ? featureText("Zum Moderator ernannt.", "Appointed as moderator.") : featureText("Moderator-Rolle entzogen.", "Moderator role removed.")
        } catch {
            toast = error.localizedDescription
        }
    }

    func toggleBanned(_ user: User) async {
        let newValue = !user.isBanned
        do {
            try await repo.setBanned(uid: user.uid, banned: newValue)
            update(user.uid) { $0.isBanned = newValue }
            toast = newValue ? "Nutzer gesperrt." : "Sperre aufgehoben."
        } catch {
            toast = "Fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    private func update(_ uid: String, _ change: (inout User) -> Void) {
        if let index = users.firstIndex(where: { $0.uid == uid }) {
            change(&users[index])
        }
    }
}

/// Moderation (nur für Admin-Konten sichtbar; serverseitig zusätzlich durch die Firestore-Regeln geschützt).
struct AdminView: View {
    var reportsOnly = false
    @EnvironmentObject private var auth: AuthViewModel
    @StateObject private var vm = AdminViewModel()
    @State private var query = ""
    @State private var moderatorTarget: User?
    @State private var banTarget: User?
    @State private var reportToBan: AdminContentReport?

    /// Nur der Admin darf Konten sperren; Moderatoren bearbeiten ausschließlich Meldungen.
    private var isAdmin: Bool { auth.currentUser?.role == .admin }

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: 12) {
                if !reportsOnly { RidiverseTextField(label: "Nutzername suchen", text: $query)
                    .padding(.horizontal, 16)
                    .onSubmit { Task { await vm.search(query) } }
                }

                if vm.isLoading {
                    ProgressView().tint(AppColor.accent).padding()
                }
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if reportsOnly {
                        HStack { Text("Gemeldete Inhalte (\(vm.reports.count))").font(.headline); Spacer() }
                            .foregroundColor(AppColor.textPrimary)
                        ForEach(vm.reports) { report in
                            reportRow(report)
                        }
                        if vm.reports.isEmpty { Text("Keine offenen Meldungen").foregroundColor(AppColor.textSecondary) }
                        }
                        if !reportsOnly {
                        ForEach(vm.users) { user in
                            row(user)
                        }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .navigationTitle(reportsOnly ? "Gemeldete Inhalte" : "Moderation")
        .navigationBarTitleDisplayMode(.inline)
        .toast($vm.toast)
        .alert(featureText("Konto wirklich sperren?","Really suspend this account?"),isPresented:Binding(get:{reportToBan != nil},set:{if !$0 {reportToBan=nil}}),presenting:reportToBan) { report in
            Button(featureText("Sperren","Suspend"),role:.destructive){reportToBan=nil;Task{await vm.resolve(report,action:"ban")}}
            Button(featureText("Abbrechen","Cancel"),role:.cancel){reportToBan=nil}
        } message: { report in Text(report.excerpt) }
        .confirmationDialog(featureText("Kontosperre ändern?","Change account suspension?"),isPresented:Binding(get:{banTarget != nil},set:{if !$0 {banTarget=nil}}),titleVisibility:.visible,presenting:banTarget) { target in
            Button(target.isBanned ? featureText("Entsperren","Unsuspend") : featureText("Sperren","Suspend"),role:target.isBanned ? nil : .destructive){banTarget=nil;Task{await vm.toggleBanned(target)}}
            Button(featureText("Abbrechen","Cancel"),role:.cancel){banTarget=nil}
        } message: { target in Text("@"+target.username) }
        .task { if reportsOnly { await vm.loadReports() } else { await vm.search("") } }
        .refreshable { if reportsOnly { await vm.loadReports() } }
        .onChange(of: query) { newValue in
            Task { await vm.search(newValue) }
        }
        .confirmationDialog(
            moderatorTarget.map { $0.isModerator ? String(format: featureText("@%@ die Moderator-Rolle entziehen?", "Remove moderator role from @%@?"), $0.username) : String(format: featureText("@%@ zum Moderator ernennen?", "Make @%@ a moderator?"), $0.username) } ?? "",
            isPresented: Binding(get: { moderatorTarget != nil }, set: { if !$0 { moderatorTarget = nil } }),
            titleVisibility: .visible,
            presenting: moderatorTarget
        ) { target in
            Button(target.isModerator ? featureText("Rolle entziehen", "Remove role") : featureText("Ernennen", "Appoint"), role: target.isModerator ? .destructive : nil) {
                moderatorTarget = nil
                Task { await vm.toggleModerator(target) }
            }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { moderatorTarget = nil }
        } message: { target in
            if !target.isModerator {
                Text(featureText("Moderatoren sehen gemeldete Inhalte und können sie freigeben, verdecken oder löschen. Konten sperren kann weiterhin nur der Admin.", "Moderators see reported content and can approve, hide or delete it. Only the admin can ban accounts."))
            }
        }
    }

    private func reportRow(_ report: AdminContentReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("\(report.type) · @\(report.reporter)").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.textPrimary)
            NavigationLink {ReportedContentDetailView(report:report,resolve:{action in await vm.resolve(report,action:action)},canBan:isAdmin)} label:{Label(featureText("Originalinhalt öffnen","Open original content"),systemImage:"arrow.up.right.square")}.tint(AppColor.accent)
            Text("Grund: \(report.reason)").font(.caption).foregroundColor(AppColor.textSecondary)
            if !report.excerpt.isEmpty { Text(report.excerpt).font(.caption).foregroundColor(AppColor.textSecondary).lineLimit(3) }
            HStack(spacing: 8) {
                reportButton("Falschmeldung", action: "dismiss", report: report)
                if !["profile","repair"].contains(report.type) {
                reportButton("Verdecken", action: "hide", report: report)
                }
            }
            HStack(spacing: 8) {
                if report.type != "profile" { reportButton("Löschen", action: "delete", report: report, destructive: true) }
                if isAdmin && report.type != "repair" { reportButton("Account sperren", action: "ban", report: report, destructive: true) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func reportButton(_ title: LocalizedStringKey, action: String, report: AdminContentReport, destructive: Bool = false) -> some View {
        RidiverseSecondaryButton(title: title, isDestructive: destructive) {
            if action == "ban" {reportToBan=report} else {Task { await vm.resolve(report, action: action) }}
        }
    }

    private func row(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                UsernameLabel(username: user.username, isVerified: user.isVerified, font: .headline, prefix: "",uid: user.uid)
                if user.isBanned {
                    Image(systemName: "nosign").foregroundColor(AppColor.error)
                }
                Spacer()
            }
            Text("@"+user.username).font(.caption).foregroundColor(AppColor.textSecondary)
            CommunityBadgeRow(badges:user.profileBadges)
            NavigationLink {CommunityToolsView(mode:"badges",targetUid:user.uid)} label:{Label(featureText("Community-Abzeichen vergeben","Award community badges"),systemImage:"rosette")}.tint(AppColor.accent)
            Text(user.email).font(.caption).foregroundColor(AppColor.textSecondary)
            if user.role != .admin { NavigationLink { SuspensionEditorView(uid:user.uid) } label: { Label(featureText("Sperre mit Grund und Dauer", "Suspend with reason and duration"),systemImage:"clock.badge.exclamationmark") } }
            if user.role == .admin {
                RidiverseChip(title: "Admin", isSelected: true)
            } else {
                if user.isModerator { RidiverseChip(title: featureText("Moderator", "Moderator"), isSelected: true) }
                RidiverseSecondaryButton(title: LocalizedStringKey(user.isModerator ? featureText("Moderator-Rolle entziehen", "Remove moderator role") : featureText("Zum Moderator ernennen", "Make moderator"))) {
                    moderatorTarget = user
                }
            }
            HStack(spacing: 10) {
                RidiverseSecondaryButton(title: user.isVerified ? "Häkchen entziehen" : "Häkchen vergeben") {
                    Task { await vm.toggleVerified(user) }
                }
                RidiverseSecondaryButton(title: user.isBanned ? "Entsperren" : "Sperren", isDestructive: !user.isBanned) {
                    banTarget = user
                }
            }
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
