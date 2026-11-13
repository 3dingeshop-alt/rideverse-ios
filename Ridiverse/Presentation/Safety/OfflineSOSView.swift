import SwiftUI

struct OfflineSOSCard: View {
    @ObservedObject private var relay = OfflineSOS.shared
    var body: some View {
        if relay.enabled {
            FeatureCard(title: featureText("SOS ohne Empfang", "SOS without signal"), beta: true) {
                Toggle(featureText("Offline-SOS nutzen", "Use offline SOS"), isOn: Binding(get: { relay.sendEnabled }, set: { value in Task { await relay.set(send: value, receive: relay.receiveEnabled) } }))
                    .tint(AppColor.accent).disabled(relay.busy)
                Text(featureText("Nach dem Countdown kann dein verschlüsseltes SOS per Bluetooth an RideVerse-Geräte in der Nähe weitergegeben werden – auch an Android. Ein Gerät mit Internet übermittelt es an den Server. Richte dies vorher mit Internet ein.", "After the countdown, your encrypted SOS can be passed by Bluetooth to nearby RideVerse devices, including Android. A device with internet submits it to the server. Set this up beforehand with internet access."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                Divider()
                Toggle(featureText("SOS anderer weiterleiten", "Pass on other users' SOS"), isOn: Binding(get: { relay.receiveEnabled }, set: { value in Task { await relay.set(send: relay.sendEnabled, receive: value) } }))
                    .tint(AppColor.accent).disabled(relay.busy)
                Text(featureText("Empfangene Pakete bleiben verschlüsselt und werden höchstens 30 Minuten zwischengespeichert. Während einer Fahrt können sie auch per Bluetooth weitergegeben werden.", "Received packets stay encrypted and are stored for at most 30 minutes. During a ride, they can also be passed on by Bluetooth."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary)
                if relay.sendEnabled || relay.receiveEnabled {
                    Label(relay.bluetoothReady ? featureText("Bluetooth bereit", "Bluetooth ready") : featureText("Bluetooth nicht bereit – Berechtigung und Bluetooth prüfen", "Bluetooth not ready – check permission and Bluetooth"), systemImage: "antenna.radiowaves.left.and.right")
                        .font(.footnote).foregroundColor(relay.bluetoothReady ? AppColor.accent : AppColor.warning)
                    Text(featureText("Für die Erkennung durch Android muss RideVerse auf diesem iPhone im Vordergrund bleiben. iOS schränkt Bluetooth im Hintergrund ein. Die Zustellung ist nicht garantiert. Kein Ersatz für 112.", "To be discovered by Android, RideVerse must stay in the foreground on this iPhone. iOS restricts Bluetooth in the background. Delivery is not guaranteed. Not a replacement for emergency services."))
                        .font(.caption).foregroundColor(AppColor.textSecondary)
                }
                if relay.testMode { Text(featureText("Testbetrieb – noch nicht für alle Nutzer freigeschaltet.", "Test mode – not yet enabled for all users.")).font(.caption).foregroundColor(AppColor.accent) }
                if let message = relay.message { Text(message).font(.footnote).foregroundColor(AppColor.warning) }
            }
        }
    }
}
