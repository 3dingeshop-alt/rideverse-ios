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
                Text(featureText("Du bekommst einen Auszug deiner Daten (Profil, Videos, Beiträge, Clubs, Geräte) als lesbare Textdatei. Chats sind Ende-zu-Ende-verschlüsselt und nicht enthalten. Einmal pro Stunde möglich.",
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
            let report = DataExportReport.text(from: result.data as? [String: Any] ?? [:])
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(featureText("RideVerse-Meine-Daten.txt", "RideVerse-My-Data.txt"))
            try Data(report.utf8).write(to: url, options: .completeFileProtection)
            fileURL = url
        } catch { message = error.clubMessage }
    }
}

/// Macht aus der Serverantwort einen gut lesbaren Text (statt JSON), den man teilen, speichern oder ausdrucken kann.
enum DataExportReport {
    static func text(from data: [String: Any]) -> String {
        var out: [String] = []
        out.append(featureText("RIDEVERSE – MEINE DATEN", "RIDEVERSE – MY DATA"))
        out.append(featureText("Erstellt am ", "Created on ") + dateText(data["exportedAtEpochMillis"]))
        out.append("")
        let profile = data["profile"] as? [String: Any] ?? [:]
        out.append(featureText("PROFIL", "PROFILE"))
        out.append(line(featureText("Nutzername", "Username"), profile["username"]))
        out.append(line(featureText("Anzeigename", "Display name"), profile["displayName"]))
        out.append(line(featureText("Beschreibung", "Bio"), profile["bio"]))
        out.append(line(featureText("Registriert am", "Registered on"), profile["createdAtEpochMillis"].map(dateText)))
        out.append(line(featureText("Fahrzeugarten", "Vehicle types"), (profile["vehicleCategories"] as? [String])?.joined(separator: ", ")))
        out.append(line(featureText("Follower", "Followers"), profile["followersCount"]))
        out.append(line(featureText("Folgt", "Following"), profile["followingCount"]))
        out.append("")
        section(featureText("VIDEOS", "VIDEOS"), data["videos"], &out) { item in
            "\(dateText(item["createdAtEpochMillis"])) – \((item["caption"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? featureText("ohne Text", "no caption")) (\(item["likeCount"] ?? 0) Likes)"
        }
        section(featureText("BEITRÄGE", "POSTS"), data["posts"], &out) { item in
            "\(dateText(item["createdAtEpochMillis"])) – \((item["text"] as? String) ?? featureText("Bild", "Image")) (\(item["likeCount"] ?? 0) Likes)"
        }
        section(featureText("CLUBS", "CLUBS"), data["clubs"], &out) { item in
            "\((item["role"] as? String) == "OWNER" ? featureText("Gründer", "Founder") : featureText("Mitglied", "Member")) – \(dateText(item["joinedAtEpochMillis"]))"
        }
        section(featureText("GERÄTE", "DEVICES"), data["devices"], &out) { item in
            "\(item["name"] as? String ?? "?") – " + featureText("zuletzt aktiv ", "last active ") + dateText(item["lastActiveAtEpochMillis"])
        }
        out.append(featureText("Hinweis: Chats sind Ende-zu-Ende-verschlüsselt und nicht enthalten.", "Note: Chats are end-to-end encrypted and not included."))
        return out.joined(separator: "\n")
    }

    private static func section(_ title: String, _ value: Any?, _ out: inout [String], _ row: ([String: Any]) -> String) {
        let items = value as? [[String: Any]] ?? []
        out.append("\(title) (\(items.count))")
        items.forEach { out.append("• " + row($0)) }
        out.append("")
    }

    private static func line(_ label: String, _ value: Any?) -> String {
        let text = (value as? String) ?? (value.map { "\($0)" } ?? "")
        return "\(label): \(text.isEmpty ? "–" : text)"
    }

    private static func dateText(_ value: Any?) -> String {
        guard let millis = (value as? NSNumber)?.doubleValue ?? (value as? Double) else { return "–" }
        return Date(timeIntervalSince1970: millis / 1000).formatted(date: .long, time: .shortened)
    }
}
