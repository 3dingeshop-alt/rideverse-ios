import SwiftUI

/// Eine sofort angezeigte Nachricht, die noch gesendet wird oder nicht ankam. Die ID ist auch die ID in Firestore.
struct ChatOutgoing: Identifiable, Equatable, Codable {
    let id: String
    let text: String
    let createdAt: Date
    var failed = false
    /// Stammt aus einem früheren Start der App.
    var restored = false

    init(text: String) {
        self.id = UUID().uuidString
        self.text = text
        self.createdAt = Date()
    }
}

/// Merkt nicht gesendete Nachrichten auf dem Gerät, je Konto und Chat eine Datei je Nachricht. So gehen sie nicht verloren,
/// wenn die App beendet wird. Die Dateien sind nur bei entsperrtem iPhone lesbar und nicht im Backup.
@MainActor enum ChatOutboxStore {
    /// Gerade im Versand (auch wenn der Chat schon geschlossen ist): nicht zusätzlich als „nicht gesendet“ zeigen.
    private static var sending: Set<String> = []

    private static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ChatOutbox", isDirectory: true)
    }
    private static func folder(_ uid: String, _ chat: String) -> URL {
        root.appendingPathComponent(uid, isDirectory: true).appendingPathComponent(chat, isDirectory: true)
    }

    static func load(uid: String, chat: String) -> [ChatOutgoing] {
        guard !uid.isEmpty else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(uid, chat), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { try? JSONDecoder().decode(ChatOutgoing.self, from: Data(contentsOf: $0)) }
            .filter { !sending.contains($0.id) }
            .map { var item = $0; item.failed = true; item.restored = true; return item }
            .sorted { $0.createdAt < $1.createdAt }
    }

    static func begin(_ item: ChatOutgoing, uid: String, chat: String) {
        guard !uid.isEmpty else { return }
        sending.insert(item.id)
        let target = folder(uid, chat)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        var directory = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        try? JSONEncoder().encode(item).write(to: target.appendingPathComponent(item.id + ".json"), options: [.atomic, .completeFileProtection])
    }

    /// Der Versuch ist gescheitert; die Datei bleibt für „Erneut“ liegen.
    static func failed(_ item: ChatOutgoing) { sending.remove(item.id) }

    static func remove(_ id: String, uid: String, chat: String) {
        sending.remove(id)
        guard !uid.isEmpty else { return }
        try? FileManager.default.removeItem(at: folder(uid, chat).appendingPathComponent(id + ".json"))
    }

    /// Beim Abmelden und Löschen des Kontos: Auf dem Gerät bleibt kein Nachrichtentext zurück.
    static func clear() {
        sending = []
        try? FileManager.default.removeItem(at: root)
    }
}

/// Eigene Blase mit „wird gesendet“ bzw. „nicht gesendet“ samt Wiederholen und Verwerfen.
struct ChatOutgoingBubble: View {
    let item: ChatOutgoing
    let retry: () -> Void
    let discard: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.text)
                    .font(.body).foregroundColor(AppColor.onBrand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(AppColor.pulse, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(item.failed ? 0.5 : 0.75)
                if item.failed {
                    HStack(spacing: RVSpacing.m) {
                        Label(featureText("Nicht gesendet", "Not sent"), systemImage: "exclamationmark.circle.fill")
                            .foregroundColor(AppColor.error)
                        Button(featureText("Erneut", "Retry"), action: retry).foregroundColor(AppColor.accent)
                        Button(featureText("Verwerfen", "Discard"), action: discard).foregroundColor(AppColor.textSecondary)
                    }
                    .font(.caption.weight(.semibold))
                } else {
                    Label(featureText("Wird gesendet", "Sending"), systemImage: "clock")
                        .font(.caption2).foregroundColor(AppColor.textSecondary)
                }
            }
        }
    }
}
