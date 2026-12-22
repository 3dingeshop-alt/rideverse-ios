import SwiftUI
import CoreLocation
import FirebaseFunctions

/// Rundknopf im Composer für „Standort teilen“. Ein Tipp öffnet die Auswahl:
///  • Einmalig: aktuelle Position als Nachricht (kein laufendes Tracking) – wie bisher.
///  • Live (15 min / 1 h / 4 h): startet die zeitlich begrenzte Live-Freigabe der Freunde-Karte (`shareFriendLocation`); im Chat
///    erscheint dazu eine Hinweis-Nachricht. Live sehen nur bestätigte Freunde (angenommene Freundschaft) auf der Freunde-Karte.
///    Auf iOS wird die Position nur aktualisiert, solange dieser Chat geöffnet ist (kein Hintergrunddienst wie auf Android).
/// Spiegelt LocationShareButton in ChatScreens.kt (Android).
struct LocationShareButton: View {
    let enabled: Bool
    let onLocation: (Double, Double) -> Void
    var onError: (String) -> Void = { _ in }
    /// Wird mit dem Ablaufzeitpunkt (Millisekunden) aufgerufen, wenn eine Live-Freigabe gestartet wurde.
    var onLive: (Double) -> Void = { _ in }

    @StateObject private var fetcher = CurrentLocationOnce()
    @State private var busy = false
    @State private var choosing = false
    @State private var liveUntil: Double = 0

    private let functions = Functions.functions(region: "europe-west3")

    private func payload(_ location: CLLocation) -> [String: Any] {
        ["latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
         "accuracy": min(200, max(0, location.horizontalAccuracy)), "capturedAt": location.timestamp.timeIntervalSince1970 * 1000]
    }

    private func fail() {
        onError(featureText("Standort konnte nicht ermittelt werden. Bitte Standortdienste einschalten.", "Could not determine your location. Please turn on location services."))
    }

    private func start(minutes: Int) {
        busy = true
        Task {
            let location = await fetcher.fetch()
            guard let location else { busy = false; fail(); return }
            if minutes == 0 {
                busy = false
                onLocation(location.coordinate.latitude, location.coordinate.longitude)
                return
            }
            // Live: Der Server legt die zeitlich begrenzte Freigabe an (Rechte und Dauer entscheidet er).
            do {
                let result = try await functions.httpsCallable("shareFriendLocation").call(["location": payload(location), "durationMinutes": minutes])
                let expires = ((result.data as? [String: Any])?["expiresAt"] as? NSNumber)?.doubleValue
                busy = false
                guard let expires else { fail(); return }
                liveUntil = expires
                onLive(expires)
            } catch { busy = false; fail() }
        }
    }

    var body: some View {
        Button { choosing = true } label: {
            ZStack {
                if busy { ProgressView().tint(AppColor.accent) }
                else { Image(systemName: liveUntil > Date().timeIntervalSince1970 * 1000 ? "location.fill.viewfinder" : "location.fill").foregroundColor(AppColor.accent) }
            }
            .frame(width: 40, height: 40)
            .background(AppColor.surfaceElevated)
            .clipShape(Circle())
            .contentShape(Rectangle())
        }
        .disabled(!enabled || busy)
        .accessibilityLabel(featureText("Standort teilen", "Share location"))
        .confirmationDialog(featureText("Standort teilen", "Share location"), isPresented: $choosing, titleVisibility: .visible) {
            Button(featureText("Einmalig senden", "Send once")) { start(minutes: 0) }
            Button(featureText("Live teilen · 15 min", "Share live · 15 min")) { start(minutes: 15) }
            Button(featureText("Live teilen · 1 h", "Share live · 1 h")) { start(minutes: 60) }
            Button(featureText("Live teilen · 4 h", "Share live · 4 h")) { start(minutes: 240) }
            Button(featureText("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(featureText("Einmalig sendet nur deinen jetzigen Standort. Live endet automatisch – Live sehen nur bestätigte Freunde (angenommene Freundschaft) auf der Freunde-Karte.",
                             "One-time sends only your current location. Live ends automatically – only confirmed friends (both agreed to the friendship) see live on the friends map."))
        }
        // Solange der Chat offen ist und die Freigabe läuft, Position alle 15 Sekunden nachführen.
        .task(id: liveUntil) {
            while liveUntil > Date().timeIntervalSince1970 * 1000 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { return }
                if let location = await fetcher.fetch() { _ = try? await functions.httpsCallable("shareFriendLocation").call(["location": payload(location)]) }
            }
        }
    }
}
