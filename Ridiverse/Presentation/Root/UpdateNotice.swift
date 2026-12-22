import SwiftUI
import FirebaseCore
import FirebaseFirestore

/// Update-Hinweis bzw. Pflicht-Update für die iOS-Version (Verteilung vorerst über die Website, nicht über den App Store).
/// Quelle ist das Firestore-Dokument appConfig/ios mit den Feldern:
///   latestVersion (z. B. "0.9.0"), latestBuild (Zahl, z. B. 47), message (optional),
///   downloadUrl (optional, Standard: Test-Seite der Website), mandatory (optional, Standard true).
/// Ist die eingetragene Version oder Build-Nummer neuer als die installierte, wird die App **gesperrt**, bis die neue Version
/// installiert ist (Pflicht-Update). Mit `mandatory: false` erscheint nur ein einmaliger, wegklickbarer Hinweis.
@MainActor
final class UpdateNoticeViewModel: ObservableObject {
    struct Notice: Equatable {
        let version: String
        let build: Int
        let message: String
        let url: URL?
        let mandatory: Bool
    }

    @Published var notice: Notice?
    /// Wegklickbarer Hinweis (nur bei `mandatory: false`).
    @Published var isShowing = false
    /// App gesperrt, bis die neue Version installiert ist.
    @Published private(set) var mustUpdate = false

    static let fallbackDownload = URL(string: "https://cellystudio.de/rideverse/testen")

    private let dismissedKey = "dismissedUpdateVersion"

    func check() async {
        guard FirebaseApp.app() != nil else { return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let currentBuild = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
        // Ohne Netz oder Lesezugriff bleibt der bisherige Zustand (ein Pflicht-Update wird nie durch einen Fehler aufgehoben oder ausgelöst).
        guard let data = try? await Firestore.firestore().collection("appConfig").document("ios").getDocument().data() else { return }

        let latest = data.string("latestVersion")
        let latestBuild = (data["latestBuild"] as? NSNumber)?.intValue ?? 0
        let versionNewer = !latest.isEmpty && Self.isVersion(latest, newerThan: current)
        let buildNewer = latestBuild > currentBuild
        guard versionNewer || buildNewer else {
            mustUpdate = false; isShowing = false; notice = nil
            return
        }
        let mandatory = (data["mandatory"] as? Bool) ?? true
        let label = latest.isEmpty ? current : latest
        let customMessage = data.string("message")
        let message = customMessage.isEmpty
            ? featureText(
                "Es gibt eine neue Version von RideVerse (\(label), Build \(max(latestBuild, currentBuild))). Du hast Version \(current) (Build \(currentBuild)). Bitte lade die neue Version herunter und installiere sie neu. Bis dahin ist die App gesperrt.",
                "There is a new version of RideVerse (\(label), build \(max(latestBuild, currentBuild))). You have version \(current) (build \(currentBuild)). Please download and install the new version. Until then the app is locked.")
            : customMessage
        notice = Notice(version: label, build: latestBuild, message: message,
                        url: URL(string: data.string("downloadUrl")) ?? Self.fallbackDownload, mandatory: mandatory)
        if mandatory {
            mustUpdate = true
            isShowing = false
        } else {
            mustUpdate = false
            if UserDefaults.standard.string(forKey: dismissedKey) == "\(label)#\(latestBuild)" { return }
            isShowing = true
        }
    }

    /// Neuere Version im App Store? Wegklickbarer Hinweis, je Version einmal. Sperrt nie.
    func checkAppStore() async {
        guard notice == nil, !mustUpdate,
              let bundle = Bundle.main.bundleIdentifier,
              let lookup = URL(string: "https://itunes.apple.com/lookup?bundleId=\(bundle)&country=de") else { return }
        var request = URLRequest(url: lookup)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (body, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let app = (json["results"] as? [[String: Any]])?.first,
              let version = app["version"] as? String else { return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard Self.isVersion(version, newerThan: current),
              UserDefaults.standard.string(forKey: dismissedKey) != "\(version)#0" else { return }
        notice = Notice(version: version, build: 0,
                        message: featureText("RideVerse \(version) ist im App Store verfügbar.", "RideVerse \(version) is available in the App Store."),
                        url: URL(string: app["trackViewUrl"] as? String ?? ""), mandatory: false)
        isShowing = true
    }

    func dismiss() {
        if let notice, !notice.mandatory {
            UserDefaults.standard.set("\(notice.version)#\(notice.build)", forKey: dismissedKey)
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

/// Sperrbildschirm beim Pflicht-Update: kein Schließen, nur Herunterladen und erneut prüfen.
struct UpdateRequiredView: View {
    let notice: UpdateNoticeViewModel.Notice
    let onRecheck: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            RVBackdrop()
            VStack(spacing: RVSpacing.l) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 52))
                    .foregroundColor(AppColor.accent)
                Text(featureText("Update erforderlich", "Update required"))
                    .font(.title2.bold())
                    .foregroundColor(AppColor.textPrimary)
                Text(notice.message)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                if let url = notice.url {
                    RidiversePrimaryButton(title: LocalizedStringKey(featureText("Neue Version laden", "Download new version"))) { openURL(url) }
                }
                Button(featureText("Erneut prüfen", "Check again"), action: onRecheck)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.accent)
            }
            .padding(RVSpacing.xxl)
        }
        .interactiveDismissDisabled()
    }
}
