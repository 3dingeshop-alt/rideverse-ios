import SwiftUI
import UserNotifications
import CoreLocation

@MainActor final class SafetyPermissionSetup: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var notifications = false
    @Published var alarm = false
    @Published var locationGranted = false
    private let manager = CLLocationManager()
    override init() { super.init(); manager.delegate = self }
    func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notifications = settings.authorizationStatus == .authorized
        locationGranted = [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus)
    }
    func notificationPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.badge,.sound])
        UIApplication.shared.registerForRemoteNotifications()
        await refresh()
    }
    func locationPermission() { manager.requestWhenInUseAuthorization() }
    func backgroundPermission() { manager.requestAlwaysAuthorization() }
    /// Beim ersten Einrichten von SOS: alle Abfragen nacheinander, jede erst nach der vorherigen Antwort.
    func requestAll() async {
        await notificationPermission()
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            await waitForLocationChange(from: .notDetermined)
        }
        if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
            await waitForLocationChange(from: .authorizedWhenInUse)
        }
        if #available(iOS 26.0, *) { alarm = await SystemSafetyAlarm.authorize() }
        OfflineSOS.shared.askBluetoothPermission()
        await refresh()
    }
    /// Wartet höchstens 20 Sekunden; lehnt jemand ab oder erscheint kein Dialog, geht es einfach weiter.
    private func waitForLocationChange(from status: CLAuthorizationStatus) async {
        for _ in 0..<80 where manager.authorizationStatus == status {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { locationGranted = [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus) }
}
struct SafetyPermissionsView: View {
    @AppStorage("sos-system-tone") private var tone="system"
    @StateObject private var model = SafetyPermissionSetup()
    var body: some View {
        Form {
            Section(featureText("Vor der ersten Fahrt", "Before your first ride")) {
                Text(featureText("Bei SOS wird dein verfügbarer Standort sofort mit deinen bestätigten Notfallkontakten geteilt, auch während des Countdowns. Du kannst die Freigabe beenden.","During SOS, your available location is shared with confirmed emergency contacts immediately, including during the countdown. You can stop sharing.")).font(.footnote)
                Button { Task { await model.notificationPermission() } } label: { Label(featureText("Benachrichtigungen erlauben", "Allow notifications"),systemImage:model.notifications ? "checkmark.circle.fill":"bell") }
                Button { model.locationPermission() } label: { Label(featureText("Standort erlauben", "Allow location"),systemImage:model.locationGranted ? "checkmark.circle.fill":"location") }
                Button(featureText("Hintergrundstandort für Fahrtbegleitung", "Background location for ride protection")) { model.backgroundPermission() }
                if #available(iOS 26.0, *) {
                    Picker(featureText("Ton auf dem Sperrbildschirm","Lock screen sound"),selection:$tone){Text(featureText("Systemalarm","System alarm")).tag("system");Text("RideVerse").tag("rideverse")}
                    Button { Task { model.alarm = await SystemSafetyAlarm.authorize() } } label: { Label(featureText("Systemalarm erlauben", "Allow system alarms"),systemImage:model.alarm ? "checkmark.circle.fill":"alarm") }
                }
                Text(featureText("Systemalarme können auf unterstützten iPhones trotz Stummschaltung klingeln. Bluetooth-Weiterleitung aktivierst du gesondert in den Sicherheitseinstellungen.", "System alarms can ring on supported iPhones despite silent mode. Enable Bluetooth relay separately in safety settings.")).font(.footnote)
                Button(featureText("SOS-Blitzlicht bei geöffneter App erlauben", "Allow SOS flashlight while the app is open")){Task{_=await AlarmAttention.allowFlash()}}
                Text(featureText("Das Blitzlicht in der App nutzt die Kameraberechtigung. Bei gesperrtem iPhone steuert iOS das Blitzlicht für Hinweise über die Bedienungshilfen.", "The in-app flashlight uses camera permission. When the iPhone is locked, iOS controls flash alerts through accessibility settings.")).font(.footnote)
                Button(featureText("Alarmton und Vibration 8 Sekunden testen", "Test alarm sound and vibration for 8 seconds")){CountdownAudio.shared.start(key:"preview",seconds:8)}
                Button(featureText("Alarmtest stoppen", "Stop alarm test")){CountdownAudio.shared.stop(key:"preview")}
            }
            Button(featureText("Geräteeinstellungen öffnen", "Open device settings")) { if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
        }.navigationTitle(featureText("Sicherheit einrichten", "Set up safety")).task { await model.refresh() }.onDisappear{CountdownAudio.shared.stop(key:"preview")}
    }
}
