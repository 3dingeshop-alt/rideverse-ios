import SwiftUI
import FirebaseFunctions

/// Konto → „Daten exportieren“: Der Server liefert einen Auszug der eigenen Daten als JSON; die Datei lässt sich teilen oder sichern.
struct DataExportView: View {
    @State private var busy = false
    @State private var fileURL: URL?
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RVSpacing.l) {
                Text(featureText("Du bekommst einen Auszug deiner Daten (Profil, Videos, Beiträge, Clubs, Geräte) als Datei. Chats sind Ende-zu-Ende-verschlüsselt und nicht enthalten. Einmal pro Stunde möglich.",
                                 "You get an extract of your data (profile, videos, posts, clubs, devices) as a file. Chats are end-to-end encrypted and not included. Once per hour."))
                    .font(.subheadline).foregroundColor(AppColor.textSecondary)
                if let message { Text(message).font(.footnote).foregroundColor(AppColor.error) }
                if let fileURL {
                    ShareLink(item: fileURL) {
                        Label(featureText("Datei teilen oder sichern", "Share or save file"), systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundColor(AppColor.onBrand).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(AppColor.pulse, in: Capsule())
                    }
                } else {
                    Button { Task { await export() } } label: {
                        Group { if busy { ProgressView().tint(AppColor.onBrand) } else { Text(featureText("Export erstellen", "Create export")) } }
                            .font(.headline).foregroundColor(AppColor.onBrand).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(AppColor.pulse, in: Capsule())
                    }
                    .disabled(busy)
                }
            }
            .padding(RVSpacing.l)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Daten exportieren", "Export data"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func export() async {
        busy = true; message = nil
        defer { busy = false }
        do {
            let result = try await Functions.functions(region: "europe-west3").httpsCallable("exportMyData").call([:])
            let data = try JSONSerialization.data(withJSONObject: result.data, options: [.prettyPrinted, .sortedKeys])
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("rideverse-daten.json")
            try data.write(to: url, options: .completeFileProtection)
            fileURL = url
        } catch { message = error.clubMessage }
    }
}
