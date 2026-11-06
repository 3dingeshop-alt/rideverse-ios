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
    @StateObject private var vm = AdminViewModel()
    @State private var query = ""

    var body: some View {
        ZStack {
            AppColor.backgroundDark.ignoresSafeArea()
            VStack(spacing: 12) {
                if !reportsOnly { RidiverseTextField(label: "Nutzername suchen", text: $query)
                    .padding(.horizontal, 16)
                    .onSubmit { Task { await vm.search(query) } }
                }

                if vm.isLoading {
                    ProgressView().tint(AppColor.volt).padding()
                }
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if reportsOnly {
                        HStack { Text("Gemeldete Inhalte (\(vm.reports.count))").font(.headline); Spacer() }
                            .foregroundColor(AppColor.onDark)
                        ForEach(vm.reports) { report in
                            reportRow(report)
                        }
                        if vm.reports.isEmpty { Text("Keine offenen Meldungen").foregroundColor(AppColor.onDarkMuted) }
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
        .task { if reportsOnly { await vm.loadReports() } else { await vm.search("") } }
        .refreshable { if reportsOnly { await vm.loadReports() } }
        .onChange(of: query) { newValue in
            Task { await vm.search(newValue) }
        }
    }

    private func reportRow(_ report: AdminContentReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("\(report.type) · @\(report.reporter)").font(.subheadline.weight(.semibold)).foregroundColor(AppColor.onDark)
            NavigationLink {ReportedContentDetailView(report:report,resolve:{action in await vm.resolve(report,action:action)})} label:{Label(featureText("Originalinhalt öffnen","Open original content"),systemImage:"arrow.up.right.square")}.tint(AppColor.volt)
            Text("Grund: \(report.reason)").font(.caption).foregroundColor(AppColor.onDarkMuted)
            if !report.excerpt.isEmpty { Text(report.excerpt).font(.caption).foregroundColor(AppColor.onDarkMuted).lineLimit(3) }
            HStack(spacing: 8) {
                reportButton("Falschmeldung", action: "dismiss", report: report)
                if !["profile","repair"].contains(report.type) {
                reportButton("Verdecken", action: "hide", report: report)
                }
            }
            HStack(spacing: 8) {
                if report.type != "profile" { reportButton("Löschen", action: "delete", report: report, destructive: true) }
                if report.type != "repair" { reportButton("Account sperren", action: "ban", report: report, destructive: true) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func reportButton(_ title: LocalizedStringKey, action: String, report: AdminContentReport, destructive: Bool = false) -> some View {
        RidiverseSecondaryButton(title: title, isDestructive: destructive) {
            Task { await vm.resolve(report, action: action) }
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
            Text("@"+user.username).font(.caption).foregroundColor(AppColor.onDarkMuted)
            CommunityBadgeRow(badges:user.profileBadges)
            NavigationLink {CommunityToolsView(mode:"badges",targetUid:user.uid)} label:{Label(featureText("Community-Abzeichen vergeben","Award community badges"),systemImage:"rosette")}.tint(AppColor.volt)
            Text(user.email).font(.caption).foregroundColor(AppColor.onDarkMuted)
            HStack(spacing: 10) {
                RidiverseSecondaryButton(title: user.isVerified ? "Häkchen entziehen" : "Häkchen vergeben") {
                    Task { await vm.toggleVerified(user) }
                }
                RidiverseSecondaryButton(title: user.isBanned ? "Entsperren" : "Sperren", isDestructive: !user.isBanned) {
                    Task { await vm.toggleBanned(user) }
                }
            }
        }
        .padding(14)
        .background(AppColor.surfaceDark)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
