import SwiftUI

@MainActor
final class AiWishReviewViewModel: ObservableObject {
    @Published var items: [AiWishItem] = []
    @Published var loading = true
    @Published var busyId: String?
    @Published var error: String?

    private let repository = AiRepository.shared

    func refresh() async {
        loading = true; error = nil
        do { items = try await repository.reviewList() } catch { self.error = error.aiMessage }
        loading = false
    }

    /// Entscheidung des Inhabers: Zustimmen (mit gewählter Dauer in Stunden) oder Ablehnen. Erst der Server vergibt das Plus.
    func decide(_ item: AiWishItem, approve: Bool, hours: Int) async {
        guard busyId == nil else { return }
        busyId = item.id; error = nil
        defer { busyId = nil }
        do {
            try await repository.reviewDecide(id: item.id, approve: approve, hours: hours)
            items.removeAll { $0.id == item.id }
        } catch { self.error = error.aiMessage }
    }
}

/// Admin: Vorschläge der Woche prüfen. Die KI empfiehlt Plus auf Zeit, der Inhaber stimmt zu, lehnt ab oder ändert die Dauer.
/// Gleiche Inhalte wie Android `AiWishReviewScreen`.
struct AiWishReviewView: View {
    @StateObject private var vm = AiWishReviewViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(featureText("Die KI empfiehlt nur. Plus auf Zeit gibt es erst, wenn du zustimmst. Die Dauer kannst du ändern.", "The AI only recommends. Time-limited Plus is granted only when you approve. You can change the duration."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if let error = vm.error { Text(error).font(.footnote).foregroundColor(AppColor.error) }
                if vm.loading { ProgressView().tint(AppColor.accent) }
                else if vm.items.isEmpty { Text(featureText("Keine offenen Vorschläge.", "No open suggestions.")).foregroundColor(AppColor.textSecondary) }
                ForEach(vm.items) { item in
                    AiWishReviewCard(item: item, busy: vm.busyId == item.id, enabled: vm.busyId == nil) { approve, hours in
                        Task { await vm.decide(item, approve: approve, hours: hours) }
                    }
                }
                Button(featureText("Neu laden", "Reload")) { Task { await vm.refresh() } }.font(.footnote)
            }
            .padding(RVSpacing.l)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Vorschläge prüfen", "Review suggestions"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.refresh() }
    }
}

private struct AiWishReviewCard: View {
    let item: AiWishItem
    let busy: Bool
    let enabled: Bool
    let onDecide: (Bool, Int) -> Void
    @State private var hours: Int

    init(item: AiWishItem, busy: Bool, enabled: Bool, onDecide: @escaping (Bool, Int) -> Void) {
        self.item = item; self.busy = busy; self.enabled = enabled; self.onDecide = onDecide
        _hours = State(initialValue: min(168, max(1, item.recommendedHours)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(item.user) · \(item.category) · \(item.score)/10").font(.headline).foregroundColor(AppColor.textPrimary)
            Text(item.summary).font(.subheadline).foregroundColor(AppColor.accent)
            Text(item.text).font(.footnote).foregroundColor(AppColor.textPrimary)
            if item.imageCount > 0 {
                Text(featureText("\(item.imageCount) Screenshot(s) wurden ausgewertet, aber nicht gespeichert.", "\(item.imageCount) screenshot(s) were evaluated but not stored.")).font(.caption).foregroundColor(AppColor.textSecondary)
            }
            if item.alreadyPlus { Text(featureText("Dieses Konto hat inzwischen Plus.", "This account now has Plus.")).font(.caption).foregroundColor(AppColor.textSecondary) }
            HStack {
                Button("−12 h") { hours = max(12, hours - 12) }.disabled(!enabled)
                Text(featureText("\(hours) Stunden Plus (Empfehlung \(item.recommendedHours))", "\(hours) hours of Plus (recommended \(item.recommendedHours))")).font(.subheadline).foregroundColor(AppColor.textPrimary).frame(maxWidth: .infinity)
                Button("+12 h") { hours = min(168, hours + 12) }.disabled(!enabled)
            }
            HStack(spacing: 16) {
                Button(featureText("Ablehnen", "Reject"), role: .destructive) { onDecide(false, hours) }.disabled(!enabled || busy)
                Button(featureText("Zustimmen · \(hours) h", "Approve · \(hours) h")) { onDecide(true, hours) }.disabled(!enabled || busy || item.alreadyPlus)
            }
        }
        .padding(RVSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
