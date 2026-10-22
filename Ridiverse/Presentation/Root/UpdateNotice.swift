import SwiftUI
import FirebaseCore
import FirebaseFirestore

/// Reiner Hinweis auf eine neue iOS-Version (kein Zwang, nichts wird automatisch installiert).
/// Quelle ist das Firestore-Dokument appConfig/ios mit den Feldern:
///   latestVersion (z.B. "0.4.1"), message (optional), downloadUrl (optional, z.B. GitHub-Actions-Seite).
/// Zeigt der Hinweis eine Version, die neuer ist als die installierte, erscheint er einmal pro Version.
@MainActor
final class UpdateNoticeViewModel: ObservableObject {
    struct Notice: Equatable {
        let version: String
        let message: String
        let url: URL?
    }

    @Published var notice: Notice?
    @Published var isShowing = false

    private let dismissedKey = "dismissedUpdateVersion"

    func check() async {
        guard FirebaseApp.app() != nil else { return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard let data = try? await Firestore.firestore().collection("appConfig").document("ios").getDocument().data() else { return }

        let latest = data.string("latestVersion")
        guard !latest.isEmpty, Self.isVersion(latest, newerThan: current) else { return }
        if UserDefaults.standard.string(forKey: dismissedKey) == latest { return }

        let customMessage = data.string("message")
        let message = customMessage.isEmpty
            ? "Es gibt eine neue Version von Rideverse (\(latest)). Du hast Version \(current). Lade die neue Version herunter und installiere sie über Sideloadly neu."
            : customMessage
        notice = Notice(version: latest, message: message, url: URL(string: data.string("downloadUrl")))
        isShowing = true
    }

    func dismiss() {
        if let notice {
            UserDefaults.standard.set(notice.version, forKey: dismissedKey)
        }
        isShowing = false
    }

    /// Vergleicht Versionsnummern wie "0.4.10" > "0.4.9" Zahl für Zahl.
    static func isVersion(_ candidate: String, newerThan installed: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = installed.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
