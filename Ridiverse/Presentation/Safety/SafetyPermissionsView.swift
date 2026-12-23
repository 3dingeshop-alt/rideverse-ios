import SwiftUI
import UserNotifications
import CoreLocation

@MainActor final class SafetyPermissionSetup: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var notifications = false
    @Published var alarm = false
    @Published var locationGranted = false
    @Published var backgroundGranted = false
    private let manager = CLLocationManager()
    override init() { super.init(); manager.delegate = self }
    func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notifications = settings.authorizationStatus == .authorized
        alarm = SystemSafetyAlarm.isAuthorized
        updateLocation()
    }
    private func updateLocation() {
        locationGranted = [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus)
        backgroundGranted = manager.authorizationStatus == .authorizedAlways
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
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { updateLocation() }
}
/// Erlaubnisse als Liste: Haken = erledigt, sonst antippen.
struct SafetyPermissionsView: View {
    /// Ohne eigene Wahl klingelt der RideVerse-Ton (gleicher Rückfall in `SystemSafetyAlarm.start`).
    @AppStorage("sos-system-tone") private var tone="rideverse"
    @StateObject private var model = SafetyPermissionSetup()
    @State private var flash = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(spacing: RVSpacing.l) {
                RVGroup {
                    row("bell.fill", featureText("Mitteilungen", "Notifications"), featureText("Damit SOS dich erreicht", "So SOS can reach you"), model.notifications) { Task { await model.notificationPermission() } }
                    RVDivider()
                    row("location.fill", featureText("Standort", "Location"), featureText("Bei SOS sofort für deine Kontakte", "Shared with your contacts immediately during SOS"), model.locationGranted) { model.locationPermission() }
                    RVDivider()
                    row("location.circle.fill", featureText("Standort im Hintergrund", "Background location"), featureText("Für die Fahrtbegleitung", "For ride protection"), model.backgroundGranted) { model.backgroundPermission() }
                    if #available(iOS 26.0, *) {
                        RVDivider()
                        row("alarm.fill", featureText("Systemalarm", "System alarm"), featureText("Klingelt auch bei Stummschaltung", "Can ring in silent mode"), model.alarm) { Task { model.alarm = await SystemSafetyAlarm.authorize() } }
                    }
                    RVDivider()
                    row("flashlight.on.fill", featureText("SOS-Blitzlicht", "SOS flashlight"), featureText("Bei geöffneter App, nutzt die Kamera-Erlaubnis", "While the app is open, uses camera permission"), flash) { Task { flash = await AlarmAttention.allowFlash() } }
                }
                if #available(iOS 26.0, *) {
                    Picker(featureText("Ton auf dem Sperrbildschirm","Lock screen sound"),selection:$tone){Text(featureText("Systemalarm","System alarm")).tag("system");Text("RideVerse").tag("rideverse")}
                        .pickerStyle(.segmented).padding(.horizontal, RVSpacing.l)
                }
                VStack(spacing: RVSpacing.s) {
                    Button { CountdownAudio.shared.start(key:"preview",seconds:8) } label: { Label(featureText("Alarm 8 Sekunden testen", "Test alarm for 8 seconds"), systemImage: "speaker.wave.3.fill") }.buttonStyle(SafetyPrimaryStyle())
                    Button(featureText("Test stoppen", "Stop test")) { CountdownAudio.shared.stop(key:"preview") }.frame(minHeight: 44)
                    Button(featureText("Geräteeinstellungen öffnen", "Open device settings")) { openSettings() }.frame(minHeight: 44)
                }
                .font(.subheadline.weight(.semibold)).padding(.horizontal, RVSpacing.l)
            }.padding(.vertical, RVSpacing.l)
        }
        .background(RVBackdrop()).foregroundColor(AppColor.textPrimary)
        .navigationTitle(featureText("Erlaubnisse", "Permissions")).navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh() }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await model.refresh() } } }
        .onDisappear{CountdownAudio.shared.stop(key:"preview")}
    }

    private func row(_ icon: String, _ title: String, _ subtitle: String, _ granted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                RVListRow(icon: icon, title: title, subtitle: subtitle, showsChevron: !granted)
                if granted { Image(systemName: "checkmark.circle.fill").foregroundColor(AppColor.success).padding(.trailing, RVSpacing.l) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(granted ? featureText("Erlaubt", "Allowed") : featureText("Noch nicht erlaubt", "Not allowed yet"))
    }

    private func openSettings() {
        if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
