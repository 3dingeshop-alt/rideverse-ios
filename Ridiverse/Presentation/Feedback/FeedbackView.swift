import SwiftUI

@MainActor
final class FeedbackViewModel: ObservableObject {
    @Published var sending = false
    @Published var sent = false
    @Published var loadingInbox = false
    @Published var inbox: [FeedbackEntry] = []
    @Published var error: String?

    private let repository = FeedbackRepository.shared

    func send(text: String, category: String) async -> Bool {
        guard !sending else { return false }
        sending = true; error = nil; sent = false
        defer { sending = false }
        do {
            try await repository.submit(text: text.trimmingCharacters(in: .whitespacesAndNewlines), category: category)
            sent = true
            return true
        } catch { self.error = (error as? FeedbackApiError)?.userMessage ?? FeedbackApiError(reason: "ERROR").userMessage }
        return false
    }

    func loadInbox() async {
        loadingInbox = true
        defer { loadingInbox = false }
        do { inbox = try await repository.list() }
        catch { self.error = (error as? FeedbackApiError)?.userMessage ?? FeedbackApiError(reason: "ERROR").userMessage }
    }

    func setStatus(_ entry: FeedbackEntry, _ status: String) async {
        // Sofort anzeigen, der Server bestätigt im Hintergrund; bei Fehler wird neu geladen.
        if let index = inbox.firstIndex(where: { $0.id == entry.id }) { inbox[index].status = status }
        do { try await repository.setStatus(id: entry.id, status: status) } catch { await loadInbox() }
    }
}

/// Feedback-Tab (zwischen Fahrt und Profil): Alle können Feedback schreiben; nur der Admin sieht zusätzlich den Eingang.
/// Gleiche Aufteilung wie Android `FeedbackScreen`. Rechte und Limits prüft der Server (`submitFeedback`, `listFeedback`).
struct FeedbackView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var vm = FeedbackViewModel()
    @State private var text = ""
    @State private var category = "idea"

    private let categories = ["idea", "bug", "praise", "other"]
    private var isAdmin: Bool { auth.currentUser?.role == .admin }

    private func label(_ id: String) -> String {
        switch id {
        case "idea": return featureText("Idee", "Idea")
        case "bug": return featureText("Problem", "Problem")
        case "praise": return featureText("Lob", "Praise")
        default: return featureText("Sonstiges", "Other")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if vm.sending || vm.loadingInbox { ProgressView().progressViewStyle(.linear).tint(AppColor.accent) }
                Text("Feedback").font(.largeTitle.bold()).foregroundColor(AppColor.textPrimary)
                Text(featureText("Was gefällt dir, was fehlt, was nervt? Dein Feedback liest nur das RideVerse-Team.", "What do you like, what is missing, what annoys you? Only the RideVerse team reads your feedback."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                HStack(spacing: RVSpacing.s) {
                    ForEach(categories, id: \.self) { id in
                        RidiverseChip(title: label(id), isSelected: category == id, onDark: false) { category = id }
                    }
                }
                TextField(featureText("Dein Feedback …", "Your feedback …"), text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .foregroundColor(AppColor.textPrimary)
                    .padding(14)
                    .background(AppColor.surfaceElevated, in: RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
                    .onChange(of: text) { value in if value.count > 2000 { text = String(value.prefix(2000)) } }
                Text("\(text.trimmingCharacters(in: .whitespacesAndNewlines).count) / 2000").font(.caption).foregroundColor(AppColor.textSecondary)
                if let error = vm.error { Text(error).font(.footnote).foregroundColor(AppColor.error).onTapGesture { vm.error = nil } }
                if vm.sent { Text(featureText("Danke – dein Feedback ist angekommen.", "Thanks – your feedback arrived.")).font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent) }
                RidiversePrimaryButton(title: LocalizedStringKey(featureText("Senden", "Send")), isLoading: vm.sending,
                                       isEnabled: text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 5 && !vm.sending) {
                    let message = text
                    Task {
                        if await vm.send(text: message, category: category) {
                            text = ""
                            if isAdmin { await vm.loadInbox() }
                        }
                    }
                }
                if isAdmin { inbox }
            }
            .padding(RVSpacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(RVBackdrop())
        .task { if isAdmin { await vm.loadInbox() } }
    }

    @ViewBuilder private var inbox: some View {
        RVSectionHeader(title: featureText("Eingang (nur für dich sichtbar)", "Inbox (visible only to you)")).padding(.horizontal, -RVSpacing.l)
        Button(featureText("Aktualisieren", "Refresh")) { Task { await vm.loadInbox() } }.foregroundColor(AppColor.accent)
        if vm.inbox.isEmpty { Text(featureText("Noch kein Feedback eingegangen.", "No feedback yet.")).font(.footnote).foregroundColor(AppColor.textSecondary) }
        ForEach(vm.inbox.filter { $0.status != "ARCHIVED" }) { entry in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(entry.user) · \(label(entry.category))").font(.footnote.weight(.semibold))
                        .foregroundColor(entry.status == "NEW" ? AppColor.accent : AppColor.textSecondary)
                    Spacer()
                    Text(Date(timeIntervalSince1970: entry.createdAt / 1000).formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundColor(AppColor.textSecondary)
                }
                Text(entry.text).foregroundColor(AppColor.textPrimary)
                Text("\(entry.platform) \(entry.appVersion)".trimmingCharacters(in: .whitespaces)).font(.caption).foregroundColor(AppColor.textSecondary)
                HStack(spacing: RVSpacing.m) {
                    if entry.status == "NEW" { Button(featureText("Gelesen", "Mark read")) { Task { await vm.setStatus(entry, "READ") } }.foregroundColor(AppColor.accent) }
                    Button(featureText("Archivieren", "Archive")) { Task { await vm.setStatus(entry, "ARCHIVED") } }.foregroundColor(AppColor.textSecondary)
                }
                .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rvCard()
        }
    }
}
