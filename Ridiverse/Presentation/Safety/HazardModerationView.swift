import SwiftUI
import FirebaseFunctions

/// Moderation der Meldungen (Admin/Moderatoren): Text, Standort und Bild vollständig einsehen,
/// ausblenden/einblenden oder löschen. Rechte prüft ausschließlich der Server. Wie Android `HazardModerationScreen`.
struct HazardModerationView: View {
    @State private var reports: [[String: Any]] = []
    @State private var images: [String: UIImage] = [:]
    @State private var busy = false
    @State private var message: String?
    @State private var pendingDelete: String?
    private let functions = Functions.functions(region: "europe-west3")

    var body: some View {
        ScrollView {
            LazyVStack(spacing: RVSpacing.m) {
                if busy { ProgressView().tint(AppColor.accent) }
                if let message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
                if reports.isEmpty && !busy && message == nil { Text(featureText("Keine Meldungen.", "No reports.")).foregroundColor(AppColor.textSecondary) }
                ForEach(reports, id: \.featureIdentity) { report in row(report) }
            }
            .padding(RVSpacing.l)
        }
        .background(AppColor.background.ignoresSafeArea())
        .navigationTitle(featureText("Meldungen moderieren", "Moderate reports"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog(featureText("Meldung endgültig löschen?", "Delete report permanently?"), isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button(featureText("Löschen", "Delete"), role: .destructive) { if let id = pendingDelete { pendingDelete = nil; Task { await act(id, "delete") } } }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) { pendingDelete = nil }
        } message: { Text(featureText("Meldung und Bild werden gelöscht.", "The report and its image are deleted.")) }
    }

    private func row(_ report: [String: Any]) -> some View {
        let id = report.featureString("id")
        let hidden = report["hidden"] as? Bool == true
        let text = report.featureString("text")
        let lat = (report["latitude"] as? NSNumber)?.doubleValue, lon = (report["longitude"] as? NSNumber)?.doubleValue
        let time = Date(timeIntervalSince1970: report.featureNumber("createdAt") / 1000).formatted(date: .abbreviated, time: .shortened)
        let place = (lat != nil && lon != nil) ? String(format: "%.4f, %.4f", lat!, lon!) : featureText("ohne Standort", "no location")
        return VStack(alignment: .leading, spacing: RVSpacing.s) {
            Text(text.isEmpty ? hazardLabel(report.featureString("category")) : text).font(.body).foregroundColor(AppColor.textPrimary)
            Text([time, place, hidden ? featureText("ausgeblendet", "hidden") : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundColor(AppColor.textSecondary)
            if let image = images[id] {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 200).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: RVRadius.m, style: .continuous))
            }
            HStack(spacing: RVSpacing.l) {
                if report["hasImage"] as? Bool == true && images[id] == nil { Button(featureText("Bild ansehen", "View image")) { Task { await loadImage(id) } } }
                Button(hidden ? featureText("Einblenden", "Show") : featureText("Ausblenden", "Hide")) { Task { await act(id, hidden ? "show" : "hide") } }.disabled(busy)
                Button(featureText("Löschen", "Delete")) { pendingDelete = id }.foregroundColor(AppColor.error).disabled(busy)
            }
            .font(.subheadline.weight(.semibold)).foregroundColor(AppColor.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .rvCard()
    }

    private func load() async {
        busy = true; defer { busy = false }
        do {
            let result = try await functions.httpsCallable("getHazardReportsAdmin").call().data as? [String: Any] ?? [:]
            reports = result.featureRows("reports"); message = nil
        } catch { message = featureText("Meldungen konnten nicht geladen werden. Ist die neue Serverversion aktiv?", "Reports could not be loaded. Is the new server version active?") }
    }

    private func act(_ id: String, _ action: String) async {
        busy = true
        do { _ = try await functions.httpsCallable("moderateHazardReport").call(["reportId": id, "action": action]); busy = false; await load() }
        catch { busy = false; message = error.localizedDescription }
    }

    private func loadImage(_ id: String) async {
        do {
            let result = try await functions.httpsCallable("getHazardReportImage").call(["reportId": id]).data as? [String: Any] ?? [:]
            if let data = Data(base64Encoded: result.featureString("base64")), let image = UIImage(data: data) { images[id] = image }
        } catch { message = error.localizedDescription }
    }
}
